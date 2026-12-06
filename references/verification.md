# 验证清单

重启前后各执行一次。

## 1. 服务 / 驱动

```powershell
foreach ($s in 'HpSvc','LudashiProtect','ProtectFilter','ComputerZ_x64') {
  "$s :: " + ((& sc.exe query $s 2>&1 | Select-Object -First 1) -join ' ')
  "  key exists: $(Test-Path "HKLM:\SYSTEM\CurrentControlSet\Services\$s")"
}
```

期望：全部“未安装”且键不存在。

## 2. 目录与进程

```powershell
"folder: $(Test-Path 'C:\Program Files (x86)\LuDaShi')"
"appdata: $(Test-Path "$env:APPDATA\LuDaShi")"
"procs: $(@(Get-CimInstance Win32_Process |
  Where-Object { $_.Name -match '(?i)lds|ludashi|computerz|hpsvc' }).Count)"
```

## 3. explorer 注入

```powershell
$e = Get-Process explorer -ErrorAction SilentlyContinue
@($e.Modules | Where-Object { $_.FileName -match '(?i)ludashi' }).Count
```

> 刚重启时可能还没加载完，稍等再查一次；结果应为 0。

## 4. 注册表残留

```powershell
# 快速检查关键功能点
foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\Ludashi',
               'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\Browser Helper Objects\{572292a9-e3ca-4818-9ae9-eb514a604d67}',
               'HKLM:\SOFTWARE\Classes\CLSID\{572292a9-e3ca-4818-9ae9-eb514a604d67}') {
  "$k = $(Test-Path -LiteralPath $k)"
}
```

全量扫描可用 `scripts/scan-ludashi.ps1`（只读）。

**可接受的残留**：

- `HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\AppListBackup\*`：Windows 的“应用列表备份”，键受 ACL 保护（管理员也只读），只是历史 JSON，不加载任何东西；
- `AppModel\StateRepository\Cache\PackageFamily\Data\d*`：AppX 状态缓存，同样受保护、无害。

## 5. 文件关联

```powershell
foreach ($e in '.zip','.rar','.7z','.iso','.cab','.vhd') {
  $hk = (Get-ItemProperty "HKLM:\SOFTWARE\Classes\$e" -ErrorAction SilentlyContinue).'(default)'
  $uc = (Get-ItemProperty "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\FileExts\$e\UserChoice" -ErrorAction SilentlyContinue).ProgId
  "{0,-6} HKLM={1,-18} UserChoice={2}" -f $e,$hk,$uc
}
```

期望：`.zip → CompressedFolder`，`.rar/.7z/.tar → ArchiveFolder`，`.iso → Windows.IsoFile`，`.cab → CABFolder`，`UserChoice` 为空。

## 6. 浏览器实测

```powershell
Get-Process chrome -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep 2
Start-Process 'C:\Users\Public\Desktop\Google Chrome.lnk'
Start-Sleep 8
Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" |
  Where-Object { $_.CommandLine -notmatch '--type=' } |
  Select-Object ProcessId,ParentProcessId,CommandLine | Format-List
```

期望：命令行没有额外 URL。

## 7. Chrome 历史：判断跳转来源

```python
# 需要 Python + sqlite3；先关闭 Chrome
import sqlite3, os, shutil, datetime
src = os.path.join(os.environ['LOCALAPPDATA'], r'Google\Chrome\User Data\Profile 2\History')
dst = os.path.join(os.environ['TEMP'], 'hist_probe.db')
shutil.copyfile(src, dst)
con = sqlite3.connect(dst); cur = con.cursor()

def ts(t):
    return (datetime.datetime(1601,1,1) + datetime.timedelta(microseconds=t)).strftime('%Y-%m-%d %H:%M:%S')

for uid, url in cur.execute("select id,url from urls where url like '%huanyu%'"):
    for vid, vt, fv, tr in cur.execute(
        "select id,visit_time,from_visit,transition from visits where url=? order by visit_time desc limit 5", (uid,)):
        ref = ''
        if fv:
            r = cur.execute("select u.url from visits v join urls u on u.id=v.url where v.id=?", (fv,)).fetchone()
            ref = r[0] if r else ''
        print(ts(vt), 'from=', ref, 'transition=', tr)
con.close()
```

`transition` 判读（Chrome `page_transition_types`）：

| 值 | 含义 |
|---|---|
| `268435462` = `0x10000006` | CHAIN_START + AUTO_TOPLEVEL → 启动页/命令行打开 |
| `-1610612730` = `0xA0000006` | SERVER_REDIRECT + CHAIN_END + AUTO_TOPLEVEL → 启动页被 302 |
| `805306368` = `0x30000000` | 普通链接/重定向 |

如果浏览器命令行里直接带 URL、父进程是 explorer，说明劫持来自 explorer 注入的 DLL（`NavLauncher64.dll` 等），不是浏览器设置。

## 8. 收尾

- 删除测试用临时文件（`%TEMP%\hist_probe.db`、探针 profile 等）；
- 备份目录确认无用后删除（通常 600 MB–1 GB）；
- 可选：清浏览器里劫持 URL 的历史记录（`History` 的 `visits`/`urls`、`Top Sites` 的 `top_sites`），避免地址栏联想。