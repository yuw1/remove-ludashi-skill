# remove-ludashi — 卸载鲁大师 / 自保护流氓软件（Windows）

一个用于 AI Agent（DeepSeek Harness）的 skill，也可以当人工操作手册用。记录了从一台真实机器上彻底清除「鲁大师」的过程，覆盖它最难对付的部分：

- 无卸载入口（卸载器已被 Defender 判定为木马删除）；
- 内核驱动 `LudashiProtect64.sys` + `svchost` 守护服务 `HpSvc` 互相“复活”；
- 删掉服务键 30 秒内被写回、删文件被驱动锁死；
- 从 `explorer.exe` 注入 `NavLauncher64.dll`，把浏览器启动劫持到 `huanyuroad.cn → 360 导航`。

## 安装

把整个 `remove-ludashi/` 目录放到任一被扫描的 skill 根目录：

| 位置 | 作用域 |
|---|---|
| `~/.dsh/skills/remove-ludashi/` | 当前用户（推荐） |
| `<项目>/.dsh/skills/remove-ludashi/` | 当前项目 |
| `~/.agents/skills/remove-ludashi/` | 跨工具共享 |

目录结构必须是 `<name>/SKILL.md`，name 用 kebab-case。放好后无需重启，DSH 的文件监听会自动发现（也可在会话里让它 “load remove-ludashi”）。

## 结构

```
remove-ludashi/
├── SKILL.md                    # 主流程（Agent 加载这个）
├── references/
│   ├── recon.md                # 只读取证命令全集
│   ├── removal.md              # 服务顺序、注册表清单、开机删除模板
│   └── verification.md         # 验证清单、Chrome 历史判读
└── scripts/
    ├── scan-ludashi.ps1        # 一键只读扫描
    └── postboot-cleanup.ps1    # SYSTEM 开机任务模板
```

## 核心结论（这也是这个 skill 的价值）

1. **必须按顺序**：先停 `HpSvc` 这类用户态守护服务，再处理驱动，最后删文件。反过来做，驱动会把服务键写回来。
2. **只按 `ImagePath` 搜服务会漏掉守护进程**——它藏在 `svchost.exe` 的 `ServiceDll` 里。这是排查了两轮重启才找到的根因。
3. `sc delete` 返回成功不代表删掉：30 秒后要复查，复活说明守护还在。
4. 运行中的内核驱动无法卸载，锁死的文件要交给**开机任务 + `PendingFileRenameOperations`**（在 SCM 加载 system-start 驱动之前执行）。
5. 浏览器跳转先看**进程命令行和父进程**：命令行带 URL、父进程是 `explorer.exe`，说明是 shell 注入，改浏览器设置没用。
6. PowerShell 5.1 的坑：无 BOM UTF-8 脚本乱码、`-Include` 要配 `-Recurse`、`'(default)'` 删不掉、没有 `Latin1` 编码。

## 安全边界

- 所有删除动作都基于取证结果，只删有证据指向目标的键和目录；通用路径和系统键不动。
- 提权、重启、删除浏览器历史等操作会明确提示，由使用者确认。
- `AppListBackup`、AppX 状态缓存这类受 ACL 保护的系统记录会被识别为“无害残留”，不会强行改 ACL。
- 建议操作前导出注册表并保留目录副本（`references/removal.md` 第 0 节）。

## 许可

本项目以 MIT 许可证发布，详见 [LICENSE](LICENSE)。