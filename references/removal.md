# 删除流程（管理员）

> 所有提权操作写进一个 `.ps1`，用 `Start-Process -Verb RunAs` 执行，日志写文件（提权窗口的 stdout 会丢）。

## 0. 备份（可回滚）

```powershell
$bk = "$env:USERPROFILE\Documents\dsh-backups\LuDaShi-$(Get-Date -Format yyyyMMdd)"
New-Item -ItemType Directory -Force -Path "$bk\registry" | Out-Null

foreach ($k in 'HKLM\SOFTWARE\WOW6432Node\Ludashi','HKCU\SOFTWARE\Ludashi',
               'HKLM\SYSTEM\CurrentControlSet\Services\LudashiProtect',
               'HKLM\SYSTEM\CurrentControlSet\Services\ProtectFilter',
               'HKLM\SYSTEM\CurrentControlSet\Services\HpSvc',
               'HKLM\SYSTEM\CurrentControlSet\Services\ComputerZ_x64') {
  reg export $k "$bk\registry\$($k -replace '[\\:]','_').reg" /y 2>$null
}

robocopy 'C:\Program Files (x86)\LuDaShi' "$bk\files" /E /R:0 /W:0 /NFL /NDL /NJH /NJS
```

## 1. 先断用户态守护（关键）

```powershell
# 服务名以取证结果为准；HpSvc 是鲁大师的守护服务
foreach ($s in 'HpSvc') {
  & sc.exe stop $s 2>&1
  Start-Sleep 3
  & sc.exe config $s start= disabled 2>&1 | Out-Null
  & sc.exe delete $s 2>&1
}
```

**不要先删驱动**：驱动被删后守护服务仍会把它写回来。必须先把 `HpSvc` 停掉，再处理驱动。

## 2. 处理驱动

```powershell
foreach ($s in 'LudashiProtect','ProtectFilter','ComputerZ_x64') {
  & sc.exe stop $s 2>&1                    # boot-start 常报 1052，正常
  & sc.exe config $s start= disabled 2>&1 | Out-Null
  & sc.exe delete $s 2>&1
}
```

**30 秒后复查**：

```powershell
foreach ($s in 'HpSvc','LudashiProtect','ProtectFilter','ComputerZ_x64') {
  "$s exists=$(Test-Path "HKLM:\SYSTEM\CurrentControlSet\Services\$s")"
}
```

任何一项复活 → 还有用户态守护未停，回到第 1 步。

## 3. 结束进程

```powershell
$names = 'Ldshelper','ComputerZ_Tray','ComputerZTinyTray','ComputerZ_CN','ComputerZService',
         'ComputerZService_x64','ComputerZMonHelper','SettingCenter','LiveUpdate360',
         'ModuleUpdate','independent_update','PowerCalculator','computercenter'
foreach ($n in $names) {
  Get-Process -Name $n -ErrorAction SilentlyContinue | ForEach-Object {
    try { $_.Kill(); "killed $($_.Name) $($_.Id)" } catch { "failed $($_.Name): $($_.Exception.Message)" }
  }
}
```

## 4. 注册表清理

### 4.1 显式键

```powershell
$keys = @(
  'HKLM:\SOFTWARE\WOW6432Node\Ludashi',
  'HKLM:\SOFTWARE\Ludashi',
  'HKCU:\SOFTWARE\Ludashi',
  # BHO
  'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Browser Helper Objects\{572292a9-e3ca-4818-9ae9-eb514a604d67}',
  # CLSID（按取证结果替换/追加）
  'HKLM:\SOFTWARE\Classes\CLSID\{572292a9-e3ca-4818-9ae9-eb514a604d67}',
  'HKLM:\SOFTWARE\Classes\CLSID\{458ffb50-f3c1-43a3-9373-06a4fd1f75d6}',
  'HKLM:\SOFTWARE\Classes\CLSID\{9B5F3F72-4E6C-4D8F-A023-B2C3D4E5F607}',
  'HKLM:\SOFTWARE\Classes\CLSID\{C3D4E5F6-A7B8-4C5D-0E1F-2A3B4C5D6E7F}',
  'HKLM:\SOFTWARE\Classes\CLSID\{BF24A1D3-5E6F-4789-A0BC-D1E2F3A4B5C6}',
  # TypeLib
  'HKLM:\SOFTWARE\Classes\TypeLib\{66BEC1C7-709A-49F3-AD91-E2272DC90524}',
  # 右键菜单 / 卸载菜单 / 回收站菜单
  'HKLM:\SOFTWARE\Classes\*\shellex\ContextMenuHandlers\OmniZipMenu',
  'HKLM:\SOFTWARE\Classes\Directory\shellex\ContextMenuHandlers\OmniZipMenu',
  'HKLM:\SOFTWARE\Classes\Directory\background\shellex\ContextMenuHandlers\OmniZipMenu',
  'HKLM:\SOFTWARE\Classes\CLSID\{645FF040-5081-101B-9F08-00AA002F954E}\shellex\ContextMenuHandlers\master_context_menu',
  'HKLM:\SOFTWARE\Classes\lnkfile\shellex\ContextMenuHandlers\LdsSysCleanUninstallMenu',
  'HKLM:\SOFTWARE\Classes\Directory\background\shell\LdsDuplicateFile',
  'HKLM:\SOFTWARE\Classes\Directory\shell\LdsDuplicateFile',
  'HKLM:\SOFTWARE\Classes\Drive\shell\LdsDuplicateFile',
  # 卸载项（若存在）
  'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Ludashi_is1'
)
foreach ($k in $keys) {
  if (Test-Path -LiteralPath $k) {
    try { Remove-Item -LiteralPath $k -Recurse -Force -ErrorAction Stop; "removed $k" }
    catch { "FAILED $k : $($_.Exception.Message)" }
  }
}
```

> 带 `*` 的键名必须用 `-LiteralPath`，否则会被通配符展开成“删所有类”。

### 4.2 ProgID 与压缩包关联

```powershell
# 删除 OmniZip* ProgID
foreach ($base in 'HKLM:\SOFTWARE\Classes','HKLM:\SOFTWARE\Classes\WOW6432Node','HKCU:\SOFTWARE\Classes') {
  Get-ChildItem -LiteralPath $base -ErrorAction SilentlyContinue |
    Where-Object { $_.PSChildName -like 'OmniZip*' } |
    ForEach-Object { Remove-Item -LiteralPath $_.PSPath -Recurse -Force; "progid removed $($_.Name)" }
}

# 扩展：清 handler、OpenWithProgids 值、恢复默认 ProgID、清 UserChoice
$exts = '.001','.002','.003','.004','.005','.006','.007','.008','.009','.010',
        '.7z','.arj','.bz2','.cab','.cpio','.deb','.dmg','.gz','.img','.iso','.lzh',
        '.lzma','.pkg','.rar','.rpm','.tar','.tgz','.udf','.vhd','.wim','.xz','.zip'
```

默认值必须用可写句柄 + .NET，不能用 `Remove-ItemProperty -Name '(default)'`：

```powershell
function Fix-Ext([Microsoft.Win32.RegistryKey]$root, [string]$baseLabel, [string]$ext) {
  $k = $root.OpenSubKey("SOFTWARE\Classes\$ext", $true)
  if (-not $k) { return }
  $def = $k.GetValue('')
  if ($def -is [string] -and $def -like 'OmniZip*') {
    $cands = @()
    $ow = $k.OpenSubKey('OpenWithProgids')
    if ($ow) { $cands = @($ow.GetValueNames() | Where-Object { $_ -notlike 'OmniZip*' }); $ow.Close() }
    if ($ext -eq '.vhd' -and $cands.Count -eq 0) { $cands = @('Windows.VhdFile') }
    $new = $null
    foreach ($c in $cands) { if ($root.OpenSubKey("SOFTWARE\Classes\$c")) { $new = $c; break } }
    if ($new) { $k.SetValue('', $new); "$baseLabel $ext -> $new" }
    else { $k.DeleteValue('', $false); "$baseLabel $ext cleared" }
  }
  $k.Close()
}
```

`UserChoice` / `UserChoiceLatest`（HKCU）也要删：

```powershell
foreach ($e in $exts) {
  foreach ($sub in 'UserChoice','UserChoiceLatest') {
    $uc = "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FileExts\$e\$sub"
    if (Test-Path -LiteralPath $uc) {
      $prog = (Get-ItemProperty -LiteralPath $uc -ErrorAction SilentlyContinue).ProgId
      if ("$prog" -like 'OmniZip*') { Remove-Item -LiteralPath $uc -Recurse -Force }
    }
  }
}
```

### 4.3 防火墙

```powershell
Get-NetFirewallRule | Where-Object { $_.DisplayName -match '(?i)computerz|ludashi' } |
  Remove-NetFirewallRule
```

## 5. AppX 外壳扩展包

```powershell
Get-AppxPackage | Where-Object { $_.Name -like 'Qilu.*' } |
  ForEach-Object { Remove-AppxPackage -Package $_.PackageFullName }
```

单个包可能耗时 1–2 分钟；若 `dllhost` 正加载其 DLL，重启后再删一次。

## 6. 目录与快捷方式

```powershell
$targets = 'C:\Program Files (x86)\LuDaShi',
           "$env:APPDATA\LuDaShi", "$env:APPDATA\Ludashi",
           'C:\ProgramData\Microsoft\Windows\Start Menu\Programs\鲁大师'
foreach ($t in $targets) {
  if (-not (Test-Path -LiteralPath $t)) { continue }
  & takeown.exe /F $t /R /D Y 2>&1 | Out-Null
  & icacls.exe $t /grant '*S-1-5-32-544:(OI)(CI)F' /T /C /Q 2>&1 | Out-Null
  try { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction Stop; "deleted $t" }
  catch { "locked $t : $($_.Exception.Message)" }
}
```

桌面/开始菜单里指向该目录的 `.lnk`、`%APPDATA%\Ludashinotification_config.json`、`%TEMP%\lds*` 一并删除。

## 7. 处理被锁死的目录：开机删除

驱动运行中无法卸载，文件锁到重启。建一个 SYSTEM 开机任务，并把驱动文件写进 `PendingFileRenameOperations`（smss 在 SCM 加载 system-start 驱动之前处理，能在驱动加载前删掉 `.sys`）：

```powershell
# 7.1 开机任务
$ps1 = "$bk\postboot-cleanup.ps1"   # 见 scripts/postboot-cleanup.ps1
$action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
  -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$ps1`""
$trigger  = New-ScheduledTaskTrigger -AtStartup
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
  -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
Register-ScheduledTask -TaskName 'LuDaShiRemovalBoot' -Action $action -Trigger $trigger `
  -Principal $principal -Settings $settings -Force

# 7.2 开机前删除加载器（双保险）
$sm = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
$existing = (Get-ItemProperty -LiteralPath $sm -Name PendingFileRenameOperations -ErrorAction SilentlyContinue).PendingFileRenameOperations
$list = New-Object System.Collections.Generic.List[string]
if ($existing) { foreach ($e in $existing) { $list.Add($e) } }
foreach ($f in 'C:\Program Files (x86)\LuDaShi\LudashiProtect64.sys',
               'C:\Program Files (x86)\LuDaShi\ProtectFilter64.sys',
               'C:\Program Files (x86)\LuDaShi\ComputerZ_x64.sys',
               'C:\Program Files (x86)\LuDaShi\lpi\HpSvc.dll',
               'C:\Program Files (x86)\LuDaShi\Utils\NavLauncher64.dll',
               'C:\Program Files (x86)\LuDaShi\Utils\master_bho_x64.dll') {
  if (Test-Path -LiteralPath $f) { $list.Add('\??\' + $f); $list.Add('') }
}
Set-ItemProperty -LiteralPath $sm -Name PendingFileRenameOperations -Value $list.ToArray() -Type MultiString
```

## 8. 重启并做二次清理

重启后：

1. 看 `postboot.log` 是否 `DELETED`；
2. `sc query` 四个服务应为“未安装”；
3. 驱动若在关机时又写回了自己的服务键，此时已无文件可加载——用管理员再删一次键即可（这次不会复活）；
4. 再跑一遍 `references/verification.md` 的检查清单。