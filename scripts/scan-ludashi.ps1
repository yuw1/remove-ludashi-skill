# 只读扫描：鲁大师 / 同类自保护流氓软件
# 不修改任何东西。管理员运行可看到更多（服务、任务、Defender 记录）。
$ErrorActionPreference = 'SilentlyContinue'

function Section($t) { "`n===== $t =====" }

Section '进程'
Get-CimInstance Win32_Process |
    Where-Object { $_.Name -match '(?i)^lds|ludashi|computerz|hpsvc' -or $_.ExecutablePath -match '(?i)ludashi' } |
    Select-Object ProcessId, ParentProcessId, Name, ExecutablePath | Format-Table -AutoSize

Section 'explorer 注入模块'
Get-Process explorer | ForEach-Object {
    $p = $_
    try {
        $p.Modules | Where-Object { $_.FileName -match '(?i)ludashi' } |
            ForEach-Object { "PID $($p.Id) -> $($_.FileName)" }
    } catch {}
}

Section '服务（ImagePath + ServiceDll）'
Get-ChildItem 'HKLM:\SYSTEM\CurrentControlSet\Services' | ForEach-Object {
    $name = $_.PSChildName
    $p = Get-ItemProperty $_.PSPath
    $par = Get-ItemProperty "$($_.PSPath)\Parameters"
    if (($p.ImagePath -match '(?i)ludashi|lpi|hpsvc|LUDA~') -or ($par.ServiceDll -match '(?i)ludashi|hpsvc|lpi')) {
        [pscustomobject]@{
            Name = $name; Display = $p.DisplayName; Start = $p.Start; Type = $p.Type
            ImagePath = $p.ImagePath; ServiceDll = $par.ServiceDll
        }
    }
} | Format-List

Section '驱动'
Get-CimInstance Win32_SystemDriver |
    Where-Object { $_.PathName -match '(?i)ludashi|computerz|protect' } |
    Select-Object Name, State, StartMode, PathName | Format-Table -AutoSize

Section '计划任务'
Get-ScheduledTask | ForEach-Object {
    $t = $_
    $acts = foreach ($a in $t.Actions) { "$($a.Execute) $($a.Arguments)" }
    if (($acts -join ' ') -match '(?i)luda|LUDA~|lds|computerz|hpsvc') {
        "TASK $($t.TaskPath)$($t.TaskName) :: $($acts -join ' | ')"
    }
}

Section 'Run 键'
foreach ($k in 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run') {
    if (Test-Path $k) {
        (Get-ItemProperty $k).PSObject.Properties |
            Where-Object { $_.Name -notlike 'PS*' -and "$($_.Value)" -match '(?i)ludashi|lds|computerz' } |
            ForEach-Object { "$k :: $($_.Name) = $($_.Value)" }
    }
}

Section '卸载项'
Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' |
    Where-Object { $_.DisplayName -match '(?i)鲁大师|ludashi|驱动大师' } |
    Select-Object DisplayName, UninstallString, InstallLocation | Format-List

Section 'AppX'
Get-AppxPackage | Where-Object { $_.Name -match '(?i)qilu|omnizip|sysclean' } |
    Select-Object Name, PackageFullName | Format-List

Section 'Defender 记录'
Get-MpThreat | Select-Object ThreatID, ThreatName, SeverityID, IsActive | Format-Table -AutoSize
Get-MpThreatDetection | Select-Object ThreatID, InitialDetectionTime, ActionSuccess, Resources | Format-List

Section 'BHO / CLSID'
$clsids = @()
Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Browser Helper Objects' | ForEach-Object {
    $clsids += $_.PSChildName
}
$clsids | Select-Object -Unique | ForEach-Object {
    $dll = (Get-ItemProperty "HKLM:\SOFTWARE\Classes\CLSID\$_\InprocServer32").'(default)'
    if ("$dll" -match '(?i)ludashi') { "BHO $_ -> $dll" }
}

Section '关键注册表键'
foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\Ludashi', 'HKCU:\SOFTWARE\Ludashi',
    'HKLM:\SYSTEM\CurrentControlSet\Services\HpSvc',
    'HKLM:\SYSTEM\CurrentControlSet\Services\LudashiProtect',
    'HKLM:\SYSTEM\CurrentControlSet\Services\ProtectFilter',
    'HKLM:\SYSTEM\CurrentControlSet\Services\ComputerZ_x64') {
    "{0,-70} {1}" -f $k, (Test-Path -LiteralPath $k)
}

Section '目录'
foreach ($d in 'C:\Program Files (x86)\LuDaShi', "$env:APPDATA\LuDaShi", "$env:APPDATA\Ludashi") {
    "$d exists=$(Test-Path -LiteralPath $d)"
}

Section '浏览器启动参数（实测）'
$chrome = 'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe'
if (Test-Path $chrome) {
    Get-Process chrome | Stop-Process -Force
    Start-Sleep 2
    Start-Process $chrome
    Start-Sleep 8
    Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" |
        Where-Object { $_.CommandLine -notmatch '--type=' } |
        Select-Object ProcessId, ParentProcessId, CommandLine | Format-List
    Get-Process chrome | Stop-Process -Force
}