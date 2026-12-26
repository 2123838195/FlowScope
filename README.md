# 流量簿 · FlowScope

**为 Clash Verge 用户做的 macOS 本机流量账本。** 在多个设备共用订阅时，查看这台 Mac 在某天用了多少流量，找到消耗最高的节点，再和套餐总用量的变化对账。

适用于 Apple 芯片 Mac，最低系统版本 macOS 14。当前版本 **1.2.0**。独立的社区项目，使用 Clash Verge Rev 提供的本地配置和 Mihomo 套接字。

![流量簿本机概览，使用虚构订阅和模拟数据](Overview.png)

*图为模拟数据。蓝色表示已识别的代理流量，绿色表示直连，橙色表示未归属。*

## 从哪里开始

- **本机概览**　点击左右箭头切换日期或整月，点日期打开日历。「更多」提供近 7 天、近 30 天、自定义范围和全部记录。点柱形图可追查高峰时段的出口节点。
- **节点排行**　点侧栏中的订阅查看节点用量，支持搜索、按上传或下载排序。删除的订阅会保留历史记录。
- **共享套餐**　选择两次订阅缓存更新，比较套餐新增和本机同期用量。可设置重置日、用量阈值，查看剩余额度和预计使用天数。
- **采集状态**　查看归属率、中断记录和按字节计算的收支核对。在导出菜单中保存 CSV 或完整的 SQLite 备份。

窗口关闭或按 ⌘Q 退出后，采集仍随内核运行。1.2.0 给日期、侧栏、数字、用量图和套餐切换加入了短过渡。自动刷新时数字直接更新，面板遵循 macOS 的「减少动态效果」设置。

## 双击安装

从 [GitHub Releases](https://github.com/2123838195/FlowScope/releases/latest) 下载 **FlowScope-1.2.0-macOS-arm64.pkg**。请使用 Apple 芯片 Mac 和 macOS 14 或更新版本。软件包已内置面板、采集器、看门狗和后台服务配置。首次安装不用编译或在终端运行脚本。

1. 先安装并配置好 Clash Verge Rev。如果已经安装流量簿，请先按 ⌘Q 退出面板。Clash 可以保持运行。
2. 双击 `.pkg` 并按安装器提示完成安装。程序只安装到当前用户的 `~/Applications/流量簿.app`，自动注册用户级 LaunchAgent。升级保留原来的记录和暂停设置。
3. 用聚焦搜索打开「流量簿」，在「采集状态」确认连接。安装后从当前用量开始记录，数据只保存在这台 Mac 上。

右上角导出菜单可在访达中打开数据目录。「管理工具」中提供暂停采集、恢复采集和恢复备份三个入口。恢复备份会覆盖当前数据，请先另存一份完整备份。

> 这个安装包没有 Developer ID 签名和 Apple 公证。macOS 可能阻止从网上下载的安装包运行。请核对下载来源和发布页的 SHA-256，参阅 [Apple 的安全说明](https://support.apple.com/zh-cn/102445)。也可以按下方步骤从源码构建。



## 从源码安装

使用装有较新版 Apple Command Line Tools 和 macOS SDK 的 Apple 芯片 Mac。源码包含构建依赖，编译时无需下载第三方库。已用 Swift 6.2 的 Swift 5 语言模式构建。请先确认本机使用 Clash Verge Rev 的默认数据目录和套接字。

```sh
git clone https://github.com/2123838195/FlowScope.git
cd FlowScope
bash build.sh
codesign --verify --deep --strict 'build/流量簿.app'
```

首次安装会写入当前用户的应用程序目录和 LaunchAgents，启用后台采集。无需管理员权限。应用采用本机临时签名，未经 Apple 公证。

```sh
bash Tools/Install.sh
open "$HOME/Applications/流量簿.app"
```

### 从源码更新已有安装

先从面板导出一份完整备份，再按 ⌘Q 退出面板。用新源码执行以下命令。更新脚本校验签名、备份旧程序和数据库，然后原位替换应用。如果两个后台文件都相同，会保留正在运行的服务。

```sh
bash build.sh
bash Tools/Update.sh
open "$HOME/Applications/流量簿.app"
```

| 操作 | 命令或位置 |
| --- | --- |
| 暂停采集并关闭自动启动 | `bash Tools/Stop.sh` |
| 恢复自动采集 | `bash Tools/Resume.sh` |
| 数据与升级前备份 | `~/Library/Application Support/FlowScope/` |
| 恢复可信的独立备份 | 退出面板后执行 `bash Tools/Restore.sh`，按提示确认。恢复会替换数据，不合并之后的记录。 |
| 卸载 | 先暂停采集，退出面板，再移除 `~/Applications/流量簿.app`。数据目录会保留。 |

## 统计口径

本机按上传和下载两个方向分别核对，**内核合计 = 已归属代理 + 直连 + 未归属**。显示值会单独四舍五入。面板展示本机经过 Mihomo 的流量，绕过内核的连接不在统计范围内。

- 通过 `/tmp/verge/verge-mihomo.sock` 只读请求内核的版本、累计量和连接快照。本地配置默认来自 `~/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/`。上游修改路径、接口或配置格式后可能需要适配。
- 第一次接入建立基线，无法回填此前的用量。采样间隔内已经关闭的连接、重名节点、动态提供者及链式出口可能无法精确归属，差额进入「未归属」。内核重启前来不及采样的尾段可能丢失。跨午夜且无法可靠拆分的增量单独列出。
- 套餐累计量来自本地订阅缓存，更新订阅后才有新快照。套餐增量与本机同期用量的差额还可能受计费倍率、上报延迟、采集中断影响，不能据此认定某个人或设备的用量。遇到额度变化、重置或覆盖不足时会标明限制。
- 不需要服务商账号、额外监听端口或云服务。数据库会保留订阅和节点显示名、用量、检查点及恢复所需标识。请妥善保管数据库、CSV 和备份。提交问题时请去掉真实节点名、配置文件、订阅链接及个人信息。

## 构建安装包

在源码根目录运行 `bash Tools/Package.sh`。如果已执行过完整的 `bash build.sh`，可使用 `bash Tools/Package.sh --from-build` 复用现有构建。安装包和 SHA-256 校验文件输出到 `build/` 目录。打包脚本使用 macOS 自带的 `pkgbuild` 和 `productbuild`，只允许当前用户目录安装，不会请求开发者证书或自动公证。

## 开发与测试

面板使用 SwiftUI、Swift Charts，采集器使用 Swift、libcurl、libyaml 和 SQLite。采集器将增量和检查点放在同一事务，单实例锁避免多个写入者。C 看门狗检查采集进度，异常退出后由用户级 LaunchAgent 重新拉起。内核退出后采集器会结束，系统保留目录变化触发和定期探测。

```sh
bash build.sh test
bash Tests/run-report.sh
bash build.sh stress
python3 Tests/Integration.py
```

请先完成常规构建。单元测试默认使用合成数据。集成测试在临时目录创建模拟内核与数据库，只暂停或结束测试自身启动的子进程。需要额外只读检查本机订阅或报表时，可在对应测试命令前加 `FLOWSCOPE_LIVE_TESTS=1`。尚未覆盖所有上游版本、连续多日运行和实际系统睡眠唤醒场景。

- `Sources/Accounting.swift`、`Catalog.swift`、`Shared.swift` 管理增量核对、归属和数据库。当前数据库版本为 1。
- `Sources/Worker.swift`、`Supervisor.c`、`Bridge.c` 负责采样、看门狗、超时和本地接口。
- `Sources/Report.swift`、`Quota.swift`、`Selection.swift` 负责报表、套餐对账和日期范围。
- `Sources/Dashboard.swift`、`PlanView.swift`、`CalendarView.swift`、`Appearance.swift`、`Motion.swift`、`PlotSeries.swift` 负责原生界面和动效。长区间及不规则时间段使用原生图表。
- 图标源文件位于 `Tools/Icon.swift`。用 `swift Tools/Icon.swift` 和 `python3 Tools/pack_icon.py` 可重建图标。

## 开源许可

流量簿采用 [MIT License](LICENSE)。

[libyaml 0.2.7](https://github.com/yaml/libyaml/tree/0.2.7) 随源码提供，保留[原始 MIT 许可](Vendor/yaml/License)。
