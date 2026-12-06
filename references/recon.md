# 取证命令（全部只读）

> 在普通用户 PowerShell 里即可执行大部分检查；`Get-MpThreat`、部分服务/任务读取可能需要管理员。

## 1. 进程与注入模块

```powershell
Get-CimInstance Win32_Process |
  Where-Object { $_.Name -match '(?i)^lds|ludashi|computerz|hpsvc' -or $_.ExecutablePath -match '(?i)ludashi' } |
  Select-Object ProcessId,ParentProcessId,Name,ExecutablePath,CommandLine | Format-List

# 关键：谁把 DLL 注入到了 explorer / dllhost
Get-Process | ForEach-Object {
  $p = $_
  try { $p.Modules | Where-Object { $_.FileName -match '(?i)ludashi' } |
        ForEach-Object { "PID $($p.Id) $($p.Name) -> $($_.FileName)" } } catch {}
}
```

## 2. 服务（务必同时看 ServiceDll）

```powershell
Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services' | ForEach-Object {
  $name = $_.PSChildName
  $p    = Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue
  $par  = Get-ItemProperty "$($_.PSPath)\Parameters" -ErrorAction SilentlyContinue
  if (($p.ImagePath -match '(?i)ludashi|lpi|hpsvc|LUDA~') -or
      ($par.ServiceDll -match '(?i)ludashi|hpsvc|lpi')) {
    [pscustomobject]@{
      Name = $name; Display = $p.DisplayName; Start = $p.Start; Type = $p.Type
      ImagePath = $p.ImagePath; ServiceDll = $par.ServiceDll
    }
  }
} | Format-List
```

> 典型漏网：`HpSvc`（`svchost.exe -k netsvcs` + `ServiceDll = ...\lpi\HpSvc.dll`），`ImagePath` 不含关键词。

## 3. 驱动

```powershell
Get-CimInstance Win32_SystemDriver |
  Where-Object { $_.PathName -match '(?i)ludashi|computerz|protect' } |
  Select-Object Name,DisplayName,State,StartMode,PathName | Format-List
```

## 4. 计划任务与自启动

```powershell
Get-ScheduledTask | ForEach-Object {
  $t = $_
  $acts = foreach ($a in $t.Actions) { "$($a.Execute) $($a.Arguments)" }
  if (($acts -join ' ') -match '(?i)luda|LUDA~|lds|computerz|hpsvc') {
    "TASK $($t.TaskPath)$($t.TaskName) :: $($acts -join ' | ')"
  }
}
cmd /c 'findstr /s /i /m /c:"LuDaShi" "C:\Windows\System32\Tasks\*" 2>nul'

# Run / RunOnce
foreach ($k in 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
               'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
               'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run') {
  if (Test-Path $k) {
    (Get-ItemProperty $k).PSObject.Properties |
      Where-Object { $_.Name -notlike 'PS*' -and "$($_.Value)" -match '(?i)ludashi|lds|computerz' } |
      ForEach-Object { "$k :: $($_.Name) = $($_.Value)" }
  }
}
```

## 5. 卸载项、AppX、Defender

```powershell
Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
                 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' |
  Where-Object { $_.DisplayName -match '(?i)鲁大师|ludashi|驱动大师' } |
  Select-Object DisplayName,UninstallString,InstallLocation,PSPath | Format-List

Get-AppxPackage | Where-Object { $_.Name -match '(?i)qilu|omnizip|sysclean' } |
  Select-Object Name,PackageFullName | Format-List

# 为什么没有卸载项？Defender 常常已经删了卸载器
Get-MpThreat | Select-Object ThreatID,ThreatName,SeverityID,IsActive | Format-List
Get-MpThreatDetection | Select-Object ThreatID,InitialDetectionTime,ActionSuccess,Resources | Format-List
```

## 6. 外壳扩展 / BHO / 关联

```powershell
# BHO
Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Browser Helper Objects',
              'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Explorer\Browser Helper Objects' -ErrorAction SilentlyContinue |
  ForEach-Object {
    $clsid = $_.PSChildName
    $dll = (Get-ItemProperty "HKLM:\SOFTWARE\Classes\CLSID\$clsid\InprocServer32" -ErrorAction SilentlyContinue).'(default)'
    if ("$dll" -match '(?i)ludashi') { "$clsid -> $dll" }
  }

# CLSID / TypeLib / handlers / ProgID 一次性扫描（C# 快速版见 scripts/scan-ludashi.ps1）
# 判定：InprocServer32 / LocalServer32 的默认值包含安装路径即命中。
```

## 7. 快捷方式与“用户到底点了什么”

```powershell
$w = New-Object -ComObject WScript.Shell
foreach ($d in "$env:USERPROFILE\Desktop", "$env:PUBLIC\Desktop",
                "$env:APPDATA\Microsoft\Windows\Start Menu",
                "$env:ProgramData\Microsoft\Windows\Start Menu",
                "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch") {
  Get-ChildItem $d -Recurse -Force -Include '*.lnk','*.url' -ErrorAction SilentlyContinue | ForEach-Object {
    if ($_.Extension -eq '.lnk') {
      $s = $w.CreateShortcut($_.FullName)
      if ($s.TargetPath -match '(?i)ludashi' -or $s.Arguments -match '(?i)http') {
        "$($_.FullName) => $($s.TargetPath) [$($s.Arguments)]"
      }
    } else { "$($_.FullName) => $((Get-Content $_.FullName -Raw))" }
  }
}
```

`UserAssist` 记录最近运行过什么（值名是 ROT13）：

```powershell
function Rot13([string]$s) {
  -join ($s.ToCharArray() | ForEach-Object {
    if ($_ -match '[a-zA-Z]') {
      $c = [int][char]$_
      if ($c -ge 97) { [char]((($c - 97 + 13) % 26) + 97) } else { [char]((($c - 65 + 13) % 26) + 65) }
    } else { $_ }
  })
}
Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\UserAssist' | ForEach-Object {
  $count = Join-Path $_.PSPath 'Count'
  if (Test-Path $count) {
    $p = Get-ItemProperty $count
    $p.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object {
      $n = Rot13 $_.Name
      if ($n -match '(?i)chrome|ludashi|\.lnk|\.url') { "$n" }
    }
  }
}
```

## 8. 浏览器

```powershell
# Chrome 启动设置（Secure Preferences 里是带 MAC 的受保护设置）
$ud = "$env:LOCALAPPDATA\Google\Chrome\User Data"
Get-ChildItem $ud -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'Preferences') } | ForEach-Object {
  $j = Get-Content (Join-Path $_.FullName 'Preferences') -Raw -Encoding UTF8 | ConvertFrom-Json
  "$($_.Name): homepage=[$($j.homepage)] restore=$($j.session.restore_on_startup) urls=$($j.session.startup_urls -join ',')"
}

# 策略（Chrome/Edge）
Get-ChildItem 'HKLM:\SOFTWARE\Policies\Google\Chrome','HKCU:\SOFTWARE\Policies\Google\Chrome',
              'HKLM:\SOFTWARE\Policies\Microsoft\Edge','HKCU:\SOFTWARE\Policies\Microsoft\Edge' -ErrorAction SilentlyContinue |
  ForEach-Object { "KEY $($_.Name)"; Get-ItemProperty $_.PSPath | Format-List }
```

## 9. 是否被 shell 注入（实测）

```powershell
# 关掉所有 Chrome 后，从桌面快捷方式启动，抓浏览器主进程命令行
Get-Process chrome -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Process 'C:\Users\Public\Desktop\Google Chrome.lnk'
Start-Sleep 8
Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" |
  Where-Object { $_.CommandLine -notmatch '--type=' } |
  Select-Object ProcessId,ParentProcessId,CommandLine | Format-List
```

- 命令行被追加了 URL，且 `ParentProcessId` 是 explorer → 外壳注入（`NavLauncher64.dll` 之类），不是 Chrome 设置。
- 命令行干净但仍跳转 → 再查浏览器设置/扩展/策略。