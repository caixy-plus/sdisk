# 闪传 SDisk · 开发进度

> 设计全文见 [DESIGN.md](DESIGN.md)。本文件记录已落地的代码切片与下一步。

## 本次已完成（可运行，`flutter analyze` 零问题，macOS 构建通过）

按设计文档优先级开发，**已忽略测试**，聚焦可运行核心：

| 模块 | 状态 | 文件 |
|---|---|---|
| 盘抽象层 | ✅ | `lib/domain/disk/`（Disk、DiskType、结构化 DiskCapabilities、FileEntry、DiskRepository） |
| 本地盘实现 | ✅ | `lib/data/disk/local_disk_repository.dart`（dart:io，防路径穿越，.part 原子写） |
| **OSS 云盘** | ✅ | `lib/data/oss/`（V1 HMAC-SHA1 签名、流式 GET/PUT/DELETE/COPY/HEAD、前缀模拟目录、分页、错误分类） |
| OSS 目录缓存 | ✅ | 30 秒共享内存 TTL；请求合并；手动刷新及写操作精确失效；占位对象 HEAD 提供目录时间 |
| 凭证安全存储 | ✅ | `lib/data/oss/credential_store.dart`（flutter_secure_storage / Keychain） |
| 盘配置持久化 | ✅ | `lib/data/disk/disk_store.dart`（JSON，重启恢复；OSS secret 从 Keychain 加载） |
| 盘注册表 + DI | ✅ | `lib/data/disk/disk_registry.dart`、`lib/core/di.dart`（get_it） |
| 传输引擎 | ✅ | `lib/domain/transfer/`（流式管道 + 并发控制 + 复制/移动事务 + 目录递归 TransferPlanner） |
| 响应式外壳 | ✅ | `lib/presentation/shell/app_shell.dart`（三断点：抽屉/窄栏/固定栏） |
| **分栏拖拽互传** | ✅ | `lib/presentation/file_list/dual_pane.dart`、`disk_pane.dart`（宽屏双栏、各自盘选择、拖拽跨栏、可调分割线） |
| 毛玻璃 UI | ✅ | `lib/presentation/theme/glass.dart`（含"减少透明度"降级） |
| 文件浏览 | ✅ | `lib/presentation/file_list/`（列表、面包屑、排序、搜索、多选） |
| 发送到… + 传输管理浮层 | ✅ | `lib/presentation/transfer/`（send_to、transfer_sheet：汇总条/暂停/重试/取消） |
| 添加云盘表单 | ✅ | `lib/presentation/disk/add_cloud_disk_sheet.dart`（字段示例 + 测试连接 + RAM 提示） |
| 标准文件操作 | ✅ | 新建文件夹、文件重命名、删除二次确认、隐藏文件切换；OSS 前缀文件夹不支持重命名 |
| 盘配置管理 | ✅ | 本地/OSS/LAN 新增；非默认盘移除二次确认；凭证同步清理 |
| 高刷新率 | ✅ | Android 请求设备最高刷新率；iOS 允许 ProMotion |
| 视觉与图标 | ✅ | 蓝色液态玻璃主题；Android/iOS/macOS/Web 全平台图标 |

### 已实现的设计要点
- **复制默认 / 移动二次确认 + 先校验后删源**（DESIGN §6.3）
- **流式管道传输**，不全量落盘（§7.1）；**目录递归展开**（§3.7）
- **结构化 capabilities**，盘能力差异显式声明（§2.2）；**OSS 前缀模拟目录**（§2.3）
- **凭证 Keychain 加密、不进配置/日志**（§11.3）；**RAM 最小授权引导**（§11.2）
- **错误分类**（鉴权/网络/限流/容量，§12.3）
- **术语统一**无"上传/下载"；**UTC→本地时区、1024 单位**（§2.5/§13.4）

## 如何运行（macOS）
```bash
flutter run -d macos
```
- 启动后默认有「本机」盘；侧栏「添加盘」可选**本地文件夹**或**阿里云 OSS**（填 Bucket/Endpoint/AK，点测试连接）。
- **单栏**（窗口较窄）：长按多选 →「发送到…」选目标盘（复制/移动）。
- **双栏**（窗口 >1024）：左右各选一个盘，**直接把文件拖到对面栏**或对面文件夹即触发传输。
- 顶部传输图标查看进度/暂停/重试；盘配置重启后保留。
- 开发期已在 `macos/Runner/DebugProfile.entitlements` 关闭 App Sandbox 以浏览任意本地文件；**上架前需重新启用沙盒 + 安全书签**（§10）。

## 真机验证记录（Android 真机）
- **应用启动**：Galaxy S23 / Android 16 经无线 adb 安装、启动成功（运行时验证，非仅编译）。
- **局域网共享盘**：`lib/data/lan/`（shelf 服务端 + 令牌 + UDP 发现 + MulticastLock）。在真机开启「共享本机」后，从同网 Mac 经真实网络验证全部通过：
  - `/ping` 返回设备名；无令牌访问 → 403；带令牌列目录 → 正确 size/mtime；
  - `/file` 下载字节级一致；`PUT` 上传 → 文件落盘、re-list 可见。
  - `LanDiskRepository` 走同一 HTTP API（已等价验证）。
- **双机局域网互传（热点拓扑）**：一加 15（热点主机）+ Galaxy S23（客户端），经 `scripts/lan_adb_e2e.sh` 全链路通过：
  - UDP 发现显示系统设备名（如「一加 15」「me 的 S23」），非通用占位名；
  - debug intent 自动共享（`sdisk_auto_share`）、自动加盘（`sdisk_auto_add_lan_host`）、App 内 `TransferManager` 复制均成功；
  - 正向（热点机 → S23）与反向（S23 → 热点机）各复制 `/share_test/*.txt` 一次，日志含 `LAN debug copy: completed`。

## 仍未完成（需真实硬件/外部环境）
| 模块 | 为什么未做 / 状态 |
|---|---|
| 局域网"两台手机 App 内发现互传" | ✅ 热点组网 + ADB 自动化脚本已验证双向复制；手动 UI 发现流程此前亦可用 |
| 蓝牙通道（BLE 分片 + ACK + 鉴权） | 代码与协议层已完成（含 MTU 协商、连接码鉴权、Android 12+ 运行时权限）；双机真机验证待做 |
| OSS 真实联调 | ✅ 真桶已验证签名、写入、列举、读取、Range、删除 |
| Android 浏览真实存储 | 本地盘默认根=应用沙盒目录；浏览全盘需 SAF/MANAGE_EXTERNAL（未实现，DESIGN §10） |

## 其它可增量项
- ✅ 同名冲突选择已接入发送 UI，默认保留两份；可选跳过或经二次确认后覆盖。
- ✅ 运行中暂停/取消可中断当前流，暂停后可继续（安全地从头重传）。续传上下文落盘和按 offset 恢复仍待实现（`TransferItem` 字段已预留 §7.2）。
- 回收站、设置页、文件预览（§3.6/§5.6/§6.6）。
- 测试体系仍需扩充；当前 64 项用例覆盖 TransferManager 事务/冲突/并发锁、OSS 缓存与配置、LAN 连接码/Range/安全、BLE 协议与分片流水线。

## 后续工作与验证入口

### 2026-07-17 全面审查修复（详见 [UPDATE.md](UPDATE.md)）

全库审查发现 P0×12 / P1×13 / 风险与改进 60+，当日完成六批修复：

- **传输引擎数据安全**：move+skip 不再删除未传输的源（含目录子孙跳过语义）；删源循环进入前与每次迭代检查中断；move 零写入失败标 `failed`（≥1 项写入才标 `partial`）；retry 对活动任务无效化；同 `(目标盘, 目标目录)` 任务串行化（DESIGN §7.3）。
- **OSS/LAN 正确性**：`x-oss-copy-source` 逐段 URL 编码（中文名 rename 可用）；PutObject 流式 MD5 与 ETag 比对；endpoint 规范化；UI 目录列表聚合全部分页；LAN `stat` 不存在即抛错；LAN Range 解析校验（非法 416）；列举遇损坏符号链接跳过。
- **UI 崩溃与死路**：TransferRiver `initState` 不再调 `MediaQuery.of`；快捷送 pop 后改用调用方 context；三个 sheet 补 mounted 检查；共享面板端口占用有失败提示；拖目录到自身子孙被拦截；两岸布局新增设置入口；删盘后两岸自动回退有效盘；共享状态关闭面板即刷新。
- **BLE 通道**：分片负载按协商 MTU 动态计算（协议上限 512 保留）；host 读请求支持 Read Blob offset；畸形分片显式拒绝、写完校验 expectedSize；WriteStart 预留 resumeFrom（>0 明确拒绝）；ACK 先订阅后发送；新增 Auth 连接码鉴权（凭证走 CredentialStore）；Android 12+ 蓝牙运行时权限（permission_handler）。
- **策略与体验**：「仅 Wi-Fi/蜂窝确认」仅对任一端为 OSS 的传输生效（LAN/本地/蓝牙免流量放行）；ENOSPC 归类 space；UpdateChecker 加 UA、版本不可解析不再误报最新；OSS/LAN 请求超时（连接 15s/空闲 30s/非流式 30s）；LAN 令牌每 IP 失败 10 次锁 60s；LAN 符号链接真实路径越界拒绝。
- **平台与工程**：macOS Release 补 network.client/server；Android `allowBackup=false`；iOS 移除未用 Bonjour 声明、显示名统一「闪传 SDisk」；E2E 脚本修复 `((i++))`/pipefail/mapfile 兼容，广播地址改运行时推导（brd），debug 令牌改 logcat 运行时解析；`lan_probe.dart` 广播地址必填；.gitignore 补密钥模式；`NEW_PLAN.md` 移至 [PLAN.md](PLAN.md)。

验证：`dart format` 0 改动；`flutter analyze` No issues found；`flutter test` **64/64**；`flutter build macos --debug` 与 `flutter build apk --debug` 均通过（合并清单确认 BLUETOOTH_* 权限合入）。遗留 backlog 见 UPDATE.md「修复状态」。

### 2026-07-02 缺陷修复验证

- `dart format lib/ test/`：通过。
- `flutter analyze`：No issues found。
- `flutter test`：6 个测试全部通过；新增传输重试、取消、暂停恢复竞态、冲突保留两份及空目录测试。
- `flutter build macos --debug`：通过，产物为 `build/macos/Build/Products/Debug/sdisk.app`。
- `flutter build apk --debug`：两次尝试均在配置 `package_info_plus` 时因 Google Maven TLS 握手失败，依赖制品未下载完成；失败发生在源码编译前，需网络恢复后重跑，不能记为 Android 编译通过。
- 局域网连接码回归修复：发现设备后不再因 `needsAuth` 缺失或错误而绕过输入框；注册层拒绝空连接码，并新增回归测试。
- 连接码修复后 `flutter build apk --debug` 首次仍遇 Google Maven TLS 握手，Flutter 自动重试后构建成功；当时 `adb devices -l` 无在线设备，因此未完成安装和双机 UI 点击验证。
- 共享端新增“跳过验证”开关（副文案“局域网内无需验证”），默认关闭；仅主动开启后才广播 `needsAuth=false`，客户端显示“无需验证”并直接连接。缺失鉴权字段的旧发现包仍默认要求连接码。

### 2026-07-21 三端模拟联调（macOS 桌面 / iOS 模拟器 / Android 模拟器互加盘）

三实例并行运行并两两互加 LAN 盘全部成功，使用 debug 自动化（`--dart-define` / intent extras，debug 固定令牌）分三个阶段错峰共享（macOS 与 iOS 模拟器共享宿主机网络栈，固定端口 49110 同一时刻只能一端监听；Android 模拟器在 NAT 后，经 `10.0.2.2` 出站、经 `adb forward` 入站）：

- P1：iOS 模拟器共享 → macOS、Android 各自自动加盘成功；
- P2：Android 模拟器共享 + `adb forward` → iOS、macOS 自动加盘成功；
- P3：macOS 共享（根=用户 Documents）→ iOS、Android 自动加盘成功；`curl` 带令牌 `/list` 返回真实目录。
- 终态：macOS 侧栏含 iPhone + Android 两个 LAN 盘且本机「共享中」；iOS/Android 芯片行各含对方两个 LAN 盘。

过程中发现并处置：

- **修复：macOS debug 构建加盘即崩（-34018）**。`flutter_secure_storage` 10.x 默认走 data-protection keychain，无签名/无 keychain-access-groups 的 debug 构建写凭证直接抛异常、应用退出。`CredentialStore` 改 `MacOsOptions(usesDataProtectionKeychain: false)`；analyze 零问题、64 测试全绿。
- **已知缺陷（待修）**：本机盘 `rootPath` 以绝对路径持久化，iOS 重装/升级后容器 UUID 变化导致「目录不存在」；应启动时校验并重解析默认根。
- **已知小瑕疵**：debug 自动化在 flutter run 重装重启时会重复执行，可能产生重复 LAN 盘（同名两条），仅影响调试脚本，不影响手动 UI 流程。
- **修复：设置弹层无法收起且未按设计稿**。根因是内容无界（`SingleChildScrollView` + `AuroraBackground` 的 `Stack/Positioned.fill`）把 `isScrollControlled` 弹层撑满全屏，遮罩被完全盖住。改为设计稿底部弹层：卡片底 + 顶部 `radiusSheet` 圆角 + 限高 85%（遮罩可见、点外可收），标题行加「关闭」按钮（桌面鼠标友好），区块容器去玻璃卡改细描边扁平卡。新增 `test/settings_sheet_test.dart` 两条回归（限高点遮罩收起 / 关闭按钮收起）。

### 2026-07-21 紧凑互传设计稿对齐重写

以交互原型 [mockups/sdisk-compact.html](mockups/sdisk-compact.html) 为基准对经典布局做了一次整体视觉/结构重写（两岸布局不动，经主题令牌自动继承新配色）：

- **主题**：深色主题整套换暖调（surface `#26211B`、卡 `#2E2820`、橙 `#FF8A3D` 附近）；`GlassPanel` overlay 去高光渐变；`AuroraBackground` 收敛为橙 + OSS 蓝双光斑；`FileTypeIcon`/`DiskAvatar` 改实色底白图标并新增 doc/aud 类别；`AppDimens.radiusRow=10`。
- **外壳/浏览**：新增盘芯片行（compact/medium）；compact 面包屑进 AppBar 副标题（可点跳段）；工具栏一行化（常驻搜索 + 排序文字钮 + 网格切换 + 更多）；文件行/网格去卡片化（扁平行、选中橙边、右侧大小列、「文件夹 · 」前缀）；选择条全胶囊三文字钮；抽屉 280 宽 +「共享本机…」入口；桌面侧栏 240。
- **双栏/传输**：中缝改橙色虚线 split-rail（竖屏带文案与「收起 ✕」、可点击发送选中项、仍可拖比例）；栏头加「浏览/目标」tag 与「N 项」计数；栏底虚线脚注（OSS 计费 + 蓝牙 <50MB）；落点改居中实心橙胶囊；ghost 写入行橙虚线样式；传输浮层标题加「传输 · 」前缀、任务卡改 28px FileTypeIcon + 文字小按钮、完成卡 0.75 淡化、排队无进度条；发送弹层「展开对面栏」改橙虚线行；修复 send_to/settings 双 handle。
- **验证**：`dart format` 0 改动；`flutter analyze` No issues found；`flutter test` 64/64；`flutter build macos --debug` 通过。明暗双主题与三断点真机目检待补。
- **刻意保留不跟稿**：发送弹层离线目标仍禁选（不演示错误卡路径）；单击打开/长按多选交互不变（不改单击选中）；桌面顶栏全局搜索未接（DiskPane cubit 提升后再做）。

### 近期优先级

产品向的阶段规划与取舍（阶段 A–D）见 [PLAN.md](PLAN.md)。

1. 完成“指定测试文件从 Android 应用沙盒传输到 OSS”的 App 内端到端演示，并通过 OSS 列举再次确认目标对象存在。
2. ~~在第二台 Android 设备安装应用，验证两台手机之间的 UDP 发现、配对和 App 内局域网传输全链路。~~ ✅ 见真机验证记录。
3. 设计 Android SAF 适配层。`file_picker.getDirectoryPath()` 返回的 `content://` 不能直接交给 `dart:io`，不能把它误当普通文件路径。
4. ~~实现 M5 蓝牙通道：BLE 分片、ACK、重传~~ ✅ 协议与代码层已完成（2026-07-17，含鉴权与 MTU 协商）；断连暂停续传（`lastAckedChunk`）与双机真机验证仍待做。
5. UI 优化与重设计（1a 优化打磨 → 1b 两岸·传输河）：分阶段方案与里程碑见 [NEW_UI.md](NEW_UI.md)。

### NEW_UI 里程碑（2026-06-30）

- **M0（P0 设计基础）✅**：`AppDimens` 间距/圆角令牌；`GlassPanel` 三级 `GlassLevel` + 选中橙边；共享组件 `FileTypeIcon` / `DiskAvatar` / `StatusDot` / `SectionLabel`；`formatRelativeTime`。
- **M1（P1-1 侧栏 + P1-2 主浏览）✅**：盘卡两行结构 + 方向语义副标题 + 离线轻点 `probe` 重连 + 长按移除；面包屑导航；搜索框；列表/网格切换；`FileTypeIcon` + 相对时间；多选汇总条（含合计大小）。
- **M2（P1-3 双栏拖拽 + P1-4 传输浮层）✅**：盘选择器卡 + 拖拽三态（拖起/拖影/虚线落点）+ 中缝把手 + OSS 计费提示；传输汇总条聚合速度；任务卡分型（进行中/蓝牙样式/错误引导/已完成）；`TransferErrorKind` + `classifyTransferError`；`aggregateSpeed`；OSS 凭证编辑模式（供「去修改密钥」）。
- **M3（P1-5 OSS 表单 + P1-6 传输偏好 + P1-7 发送到…）✅**：RAM 安全提示条 + `url_launcher`「如何获取?」+ 测试通过高亮添加按钮；`wifiOnlyTransfer` / `confirmOnCellular` 设置与入队前 `guardTransferEnqueue`；发送到盘列表副标题 + `DiskAvatar`；依赖 `connectivity_plus`。
- **M4（P2 两岸·传输河桌面）✅**：`lib/presentation/shores/`（盘坞、两岸页、传输河、传输坞）；设置「首页布局：经典/两岸」；`DiskPane` 受控两岸模式 + 幽灵写入行；`TransferStatsStore` 今日统计；`TransferCubit` 速度环形采样 + 全部暂停/继续；`showSendToDialog(fixedDstDiskId)`。
- **M5（P2-5 快捷送 + P2-6 手机两岸）✅**：`quick_send_sheet.dart`（选中摘要 + 目标盘列表 + 最近目标 + ↵ 复制直达）；`SettingsCubit.recordRecentSend` 持久化；`ShoresPage` 接线 ⌘K / Ctrl+K 与 ⚡ 按钮；Compact + 两岸模式 → 上下岸 + 横向传输河 + 可展开传输坞。
- **M5 收尾（空/离线态）✅**：`file_placeholders.dart`（离线重连 +「试试下一步」空态 + 首屏添加盘引导条）；`DiskPane` / `FileBrowser` 接入。
- **蓝牙通道（DESIGN M5）✅ 基础全链路**：`BleHost`（`ble_peripheral` GATT 服务端）+ `BleClient`（`flutter_blue_plus` 中心端）+ `BleChunkPipeline` 分片 ACK；`BluetoothDiskRepository` 完整 list/read/write/delete；「共享本机」面板可开蓝牙共享；添加盘时连接校验 + 按服务 UUID 扫描。
- `flutter analyze`：No issues found；`flutter test`：14 项通过。
- 待做：双机真机验证；BLE 断连暂停续传（`lastAckedChunk`）与传输卡信号强度实时数据。

### Android 真机验证方式

完整 ADB 安装、热点组网、协议探测（`scripts/lan_probe.dart`）、`curl` 校验与双机 E2E 清单见 [AGENTS.md § Android ADB run/debug automation](../AGENTS.md#android-adb-rundebug-automation)。

- Android SDK adb：`~/Library/Android/sdk/platform-tools/adb`。
- 先运行 `adb devices -l` 获取当前设备 ID，不要在文档中固化可能漂移的网络地址。
- 构建并覆盖安装：

  ```bash
  flutter build apk --debug
  adb -s <device-id> install -r build/app/outputs/flutter-apk/app-debug.apk
  ```

- Android 默认本地盘位于应用的 `getApplicationDocumentsDirectory()`。调试包可借助 `run-as com.sdisk.sdisk` 放入测试载荷；不要把真实凭证写进命令历史或项目文档。

### OSS 验证

- 真桶检查脚本：`tool/oss_check.dart`。
- 凭证只能通过环境变量或应用安全存储注入，禁止进入 Markdown、源码、配置 JSON 或日志。
- OSS 写入需要预知大小（`writeRequiresFullSize`）；`TransferPlanner` 使用条目大小提供该值。
- OSS 文件夹是对象前缀：新建使用零字节 `path/` 占位对象；目录不可重命名；目录删除递归清理前缀。

### 已知边界

- 分栏 `disk_pane.dart` 尚未提供与单栏 `file_browser.dart` 完全一致的增删改菜单。
- 暂停/取消可中断当前流；续传上下文落盘与按 offset 恢复仍未实现（恢复=从头安全重传）。
- 删除目前为永久删除并二次确认，尚未接入本地系统回收站或 OSS 版本恢复提示。
- 共享地址选择会优先局域网 IPv4；长流程验证前仍应重新确认设备网络与 adb 连接。
- 移动始终遵守“目标写入并验证后才删除源”；失败保留源并标记 `partial`。
