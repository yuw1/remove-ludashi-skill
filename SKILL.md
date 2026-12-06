---
name: remove-ludashi
description: Use when removing 鲁大师 (LuDaShi) or similar self-protecting Chinese grayware/PUP on Windows — missing uninstall entry, kernel driver plus svchost watchdog that resurrects deleted services, browser homepage hijacked to huanyuroad/360 navigation. Covers evidence gathering, ordered removal, boot-time deletion of locked drivers, and verification.
whenToUse: The user asks to uninstall or clean 鲁大师/LuDaShi, says it "cannot be uninstalled" or "keeps coming back", or reports Chrome/Edge opening huanyuroad or 360 navigation on startup.
---

# 卸载鲁大师（LuDaShi）与同类自保护流氓软件

## 这个 skill 解决什么问题

鲁大师不是普通软件：它安装两个内核驱动 + 一个 `svchost` 守护服务（`HpSvc`），删掉服务键 30 秒内会被自动写回，删文件被驱动锁死，浏览器启动时被注入推广链接。常规“结束进程 → 删目录 → 清注册表”必然失败，表现为“删了又回来”。

核心原则：**先断用户态守护，再处理内核驱动，最后动文件；锁定的文件交给“开机删除”在驱动加载前处理，然后由用户重启验证。**

## 硬规则

- 需要管理员权限。UAC 提示属于系统行为；把每批操作写成一个 `.ps1`，用 `Start-Process -Verb RunAs` 启动，不要依赖交互式输出。
- 动手前先 `reg export` 导出相关键并记录目录清单；日志写到固定路径（提权进程的 stdout 常常丢失）。
- 不要替用户重启：内核驱动只能靠重启卸载，必须由用户确认。
- 不要删除通用路径（如 `C:\Program Files (x86)\Temp`）或系统键；只删有证据指向目标的键。
- 每一步都验证（`sc query`、`Test-Path`、模块枚举），不要假设成功。

## 流程

### 阶段 0 取证（只读）

按 `references/recon.md` 执行。必须覆盖：

1. 进程，以及 `explorer.exe` 已加载的模块；
2. 服务：**同时按 `ImagePath` 和 `Parameters\ServiceDll` 过滤**。只看 ImagePath 会漏掉 `svchost` 宿主的守护服务——这是本 skill 最重要的一课；
3. 驱动（`Win32_SystemDriver` + Services 键）；
4. 计划任务（含动作与任务文件内容）、Run/RunOnce、启动目录；
5. 卸载项、AppX 包、BHO/CLSID/外壳扩展/文件关联；
6. Defender 记录：`Get-MpThreat`、`Get-MpThreatDetection`，常能解释“卸载项为什么不存在”；
7. 浏览器：`Preferences`/`Secure Preferences`/策略/快捷方式/`UserAssist`。

### 阶段 1 断守护（顺序是关键）

1. `sc stop HpSvc`（或实际守护服务名）→ 成功后再 `sc config ... start= disabled` + `sc delete`。
2. 处理驱动：`sc stop`（boot-start 常返回 1052，属正常）→ `sc config start= disabled` → `sc delete`。
3. 结束残留进程。
4. **30 秒后复查服务键**：若复活，说明还有用户态守护未停，回到第 1 步。

### 阶段 2 清注册表

按 `references/removal.md` 的键清单处理：BHO、CLSID、TypeLib、`ContextMenuHandlers`、ProgID、扩展默认值/`OpenWithProgids`/`UserChoice`/`UserChoiceLatest`、卸载项、防火墙规则。

### 阶段 3 文件与目录

`takeown` → `icacls` → 删除。被驱动锁定时：

- 建 SYSTEM 开机任务（`-AtStartup`）删除整目录并自删任务；
- 同时把驱动 `.sys` 与注入 DLL 写入 `PendingFileRenameOperations`（smss 在 SCM 加载 system-start 驱动之前处理），双重保险。

模板见 `references/removal.md`。

### 阶段 4 浏览器劫持

- 看浏览器进程命令行是否被追加 URL；父进程是 `explorer.exe` 说明是 shell 注入，而非浏览器设置。
- Chrome 历史 `visits.transition` 判读：`0x10000006` = 启动页/命令行；`0xA0000006` = 启动页 + 服务器重定向。
- 逐个排除：Homepage/Startup 设置、策略、扩展、快捷方式参数、AppX 外壳扩展。
- 清完注册表后重启 `explorer.exe` 卸载注入 DLL，再实测启动。

### 阶段 5 重启与验证

按 `references/verification.md` 全量复查：服务/驱动/目录/AppData/BHO/关联/浏览器实测/残留记录。

## 常见坑

- PowerShell 5.1 读无 BOM 的 UTF-8 脚本会乱码 → 脚本保存为 **UTF-8 with BOM**。
- `Get-ChildItem -Include` 必须配合 `-Recurse` 或通配路径使用。
- `Remove-ItemProperty -Name '(default)'` 无效 → 用 .NET `OpenSubKey(path, $true).DeleteValue('', $false)`（可写句柄）。
- PS 5.1 没有 `[Text.Encoding]::Latin1` → 用 `GetEncoding(28591)`。
- `sc delete` 成功不等于删掉：驱动会重写自己的键，30 秒后复查。
- `AppListBackup`、`PackageFamily\Data` 等系统缓存键受 ACL 保护，管理员也只读，属无害残留，不要硬改 ACL。
- Chrome 的 `Secure Preferences` 带 MAC，直接改会被重置；优先从设置/扩展/策略层面处理。

## 参考文件

| 文件 | 用途 |
|---|---|
| `references/recon.md` | 只读取证命令全集 |
| `references/removal.md` | 服务、注册表、开机删除的完整命令与模板 |
| `references/verification.md` | 验证清单与浏览器历史查询 |
| `scripts/scan-ludashi.ps1` | 一键只读扫描 |
| `scripts/postboot-cleanup.ps1` | 开机删除模板（由 SYSTEM 任务调用） |