# SSHub Windows 功能完善清单

对照基线为本地 4.11.0（68e71ce）及当前未提交的 Windows 三栏改动，以及 [XTerminal 官方桌面文档](https://docs.xterminal.cn/)。未实测 XTerminal 安装包、不同版本或付费范围。优先级按 Windows 管理 Linux 服务器的日常操作排列。下列验收目标是对 SSHub 的建议。

## 已有能力

- [工作区](../lib/features/ssh/presentation/widgets/windows_workspace.dart)有可调宽三栏、服务器和 Shell 两级标签、双窗格、搜索、命令片段、交互工作流和断线重连。
- [文件树](../lib/features/ssh/presentation/widgets/workspace_tree.dart)有文件及目录上传、右键菜单、权限及所有者修改、删除确认。独立文件浏览器另有多选、搜索和批量操作。双击文本文件可在终端上方编辑并用 Ctrl+S 保存。
- [传输队列](../lib/features/sftp/presentation/cubit/sftp_cubit.dart)有单文件暂停、续传和掉线恢复。XTerminal [传输说明](https://docs.xterminal.cn/sftp/transfer/)将失败重试描述为从头开始，不能把所有重试视为断点续传。
- 已有应用锁、隐藏指定标签、加密备份、默认只读、同类型主机指纹变更拒绝和大段粘贴提示。保留本地离线使用方式。

## P0　日常操作与数据保护（5 项）

1. [ ] **目录跟随**（[文件浏览器](https://docs.xterminal.cn/sftp/browser/)）　为每个 Shell 记录工作目录，执行 cd 或切换标签时按开关定位文件树。测试中文、空格路径。无法可靠获取目录时允许手动定位，点击目录不自动执行命令。
2. [ ] **编辑器增强**（[远程编辑](https://docs.xterminal.cn/sftp/remote-edit/)）　增加行号、语法高亮、行跳转、查找替换。先覆盖 Shell、JSON、YAML、Nginx、日志。遇到非 UTF-8、二进制或截断内容时禁止静默覆盖。
3. [ ] **树内常用操作**（[文件浏览器](https://docs.xterminal.cn/sftp/browser/)）　复用独立 SFTP 页的新建目录、多选、批量下载，补新建文件、复制绝对路径。右键操作准确指向目标节点，只读时明确提示如何解锁。
4. [ ] **上传与冲突处理**（[上传下载](https://docs.xterminal.cn/sftp/transfer/)）　保留现有文件和文件夹上传按钮，增加多文件选择及剪贴板文件粘贴。提交前展示主机和目录。冲突可选覆盖、跳过、保留两份或应用到整批。切换服务器不改变上传目标。
5. [ ] **主机身份确认**（自主加固）　[当前逻辑](../lib/features/ssh/data/datasources/ssh_client_factory.dart#L105)自动记住未知类型的主机密钥。首次连接或新增类型时展示可核对的指纹，拒绝后 Shell、SFTP 和监控均不继续。确认过的同一指纹无需重复询问。

## P1　效率和多主机管理（7 项）

6. [ ] **多文件编辑**（自主增强）　上半区增加文件标签，按服务器和完整路径区分同名文件。切换 Shell、关闭其他标签或返回首页时防止丢失草稿。上下分隔线可拖动。
7. [ ] **Shell 标签管理**（自主增强）　[现有新建快捷键](../lib/features/ssh/presentation/widgets/terminal_session_view.dart#L537)打开服务器选择器。增加独立的新建 Shell 快捷键、重命名、排序、复制会话及关闭其他 Shell。分屏操作跟随焦点。
8. [ ] **命令块**（[终端能力](https://docs.xterminal.cn/)）　仅在当前终端展示命令、退出码、耗时和输出边界，不另存命令记录，支持只复制本次结果。不兼容的 Shell 回退到普通终端。
9. [ ] **传输中心**（[传输管理](https://docs.xterminal.cn/sftp/transfer/)）　跨标签查看任务、文件数、速率、失败原因。保留单文件续传，文件夹任务支持只重试失败文件。
10. [ ] **连接中心**（[连接管理](https://docs.xterminal.cn/connections/overview/)）　增加多级分组、收藏、最近、常用、排序和批量移动。搜索及最近列表遵循已锁定标签限制。
11. [ ] **登录凭据管理**　支持连接时询问密码或引用已有凭据。取消输入后停止连接，未选择保存时不将密码写入磁盘。
12. [ ] **监控详情**（[服务器监控](https://docs.xterminal.cn/advanced/server-monitor/)）　在现有资源曲线、汇总网速和进程列表上增加网卡切换、累计流量、磁盘读写、TCP 延迟、进程搜索与排序。未采集到的数据明确标为不可用。

## 发布前验证

- [ ] 在授权的测试服务器验证大目录、中文路径、无写权限、空间不足、断线重连。
- [ ] 两台服务器各开两个 Shell，交替编辑同名文件并上传文件夹，核对主机、路径、命令和任务互不串用。
- [ ] 在 Windows 100%、125%、150% 缩放下检查最小窗口、最大化、折叠和快捷键焦点。
