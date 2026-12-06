# 开机清理模板：由 SYSTEM 权限的计划任务在启动时调用。
# 用途：删除被内核驱动锁死、无法在线删除的安装目录，并清理 AppX 残留。
# 成功（目录已消失）时自删任务；失败则保留任务，下次开机重试。
#
# 安装示例（管理员）：
#   $action    = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
#                  -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$PSScriptRoot\postboot-cleanup.ps1`""
#   $trigger   = New-ScheduledTaskTrigger -AtStartup
#   $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
#   Register-ScheduledTask -TaskName 'LuDaShiRemovalBoot' -Action $action -Trigger $trigger -Principal $principal -Force

param(
    [string]$Target = 'C:\Program Files (x86)\LuDaShi',
    [string]$TaskName = 'LuDaShiRemovalBoot',
    [string]$LogDir = "$env:ProgramData\LuDaShiRemoval"
)

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$log = Join-Path $LogDir 'postboot.log'

function W([string]$m) {
    Add-Content -LiteralPath $log -Value ("{0} {1}" -f (Get-Date -Format 'HH:mm:ss'), $m) -Encoding UTF8
}

Set-Content -LiteralPath $log -Value ("START " + (Get-Date -Format o)) -Encoding UTF8

# 等驱动加载阶段过去，避免和系统启动竞争
Start-Sleep -Seconds 15

if (Test-Path -LiteralPath $Target) {
    try {
        & attrib.exe -R -S -H "$Target\*" /S /D 2>&1 | Out-Null
        & takeown.exe /F $Target /R /D Y 2>&1 | Out-Null
        & icacls.exe $Target /grant '*S-1-5-32-544:(OI)(CI)F' /T /C /Q 2>&1 | Out-Null
        Remove-Item -LiteralPath $Target -Recurse -Force -ErrorAction Stop
        W "DELETED $Target"
    } catch {
        W "DELETE FAILED: $($_.Exception.Message)"
    }
} else {
    W "already gone: $Target"
}

# AppX 包被移除后可能留下的目录
foreach ($d in (Get-ChildItem 'C:\Program Files\WindowsApps' -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'Qilu.*' })) {
    W "winapps leftover: $($d.FullName)"
    try {
        & takeown.exe /F $d.FullName /R /D Y 2>&1 | Out-Null
        & icacls.exe $d.FullName /grant '*S-1-5-32-544:(OI)(CI)F' /T /C /Q 2>&1 | Out-Null
        Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction Stop
        W "  removed"
    } catch {
        W "  FAILED: $($_.Exception.Message)"
    }
}

$remain = 0
if (Test-Path -LiteralPath $Target) {
    $remain = @(Get-ChildItem -LiteralPath $Target -Recurse -Force -ErrorAction SilentlyContinue).Count
}
W "remaining=$remain"

if ($remain -eq 0) {
    $r = (& schtasks.exe /Delete /TN $TaskName /F 2>&1) -join ' '
    W "task delete -> $r"
} else {
    W "keeping task for next boot"
}
W "END"