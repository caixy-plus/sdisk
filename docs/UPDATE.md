# SDisk 全面审查与修复改进建议（UPDATE）

> 2026-07-17 全库审查（domain / data / presentation / 测试 / 脚本 / 平台配置，约 1.25 万行 Dart）。
> 审查基线：`flutter analyze` → No issues found；`flutter test` → 14 项全部通过。
> 已对照 [BUG_LIST.md](BUG_LIST.md)（2026-07-02 修复归档）去重，本文件全部为**新发现**。
> 当前状态与排期以 [PROGRESS.md](PROGRESS.md) 为准；本文件修复完成后应归档并更新 PROGRESS。

## 修复状态（2026-07-17 当日完成）

**第二节 P0（12 项）与第三节 P1（13 项）已全部修复**；第六节制定的六批计划已执行完毕。
验证：`dart format` 0 改动、`flutter analyze` No issues found、`flutter test` **64/64 通过**（原 14 → 64，新增 move 事务、冲突策略、同目标锁、Range 解析、endpoint 规范化、ETag 校验、蜂窝 guard 类型感知、错误分类、LAN 防爆破/符号链接防护、BLE 协商/鉴权/分片校验等用例）、`flutter build macos --debug` 与 `flutter build apk --debug` 均通过（Android 合并清单已确认 BLUETOOTH_* 权限合入）。

批次内承诺的 R 项已修复：R1、R3、R6、R7、R8、R9、R13、R15、R18、R20、R23、R24、R25、R26、R28①③、R29、R30；改进建议 §五-9（ETag）、§五-10（endpoint）、§五-25（PLAN 迁移）、§五-30（模板残留）已落地。

**留作 backlog（本轮未修）**：R2（planner 符号链接环）、R4（partial move 重试幂等）、R5、R10、R11、R12、R14、R16、R17、R19、R21、R22、R27、R28②（git 初始化待用户确认首次提交）、§五 1-8（性能项）、§五 11-15、§五 19-24（测试扩充余项）、§五 26-29、§五 31-36。这些条目在下文保留原文，按优先级排入后续迭代。

## 一、结论速览

| 级别 | 数量 | 说明 |
|---|---|---|
| P0 必修（数据丢失 / 功能不可用 / 必崩） | 12 | 见第二节 |
| P1 应尽快修（真实可达的崩溃、卡死、错误行为） | 13 | 见第三节 |
| P2 风险与隐患 | 20+ | 见第四节 |
| 改进建议（性能 / 工程 / 测试 / 依赖） | 30+ | 见第五节 |

三处最值得优先处置的问题：

1. **移动 + 跳过同名 = 静默丢数据**（P0-1）：引擎层缺陷，任何入口可达。
2. **OSS 中文文件名重命名必然失败**（P0-2）：已发布功能，中文用户高频踩中。
3. **BLE 分片帧超过 ATT 写入上限**（P0-3）：协议常量与平台上限硬冲突，蓝牙通道"做完也跑不通"，必须在 BLE 里程碑开工前先修。

---

## 二、P0 必修缺陷

### P0-1 【数据丢失】移动任务配合「跳过同名」会删除未传输的源文件

- 位置：`lib/domain/transfer/transfer_manager.dart:169-171`（skip 直接 return）+ `:104-112`（move 收尾无条件删除全部源）；UI 允许该组合：`lib/presentation/transfer/send_to.dart:229-270`。
- 问题：`_transferOne` 命中 `ConflictPolicy.skip` 时什么都不写就返回，而 move 收尾对 `task.items` **全部**执行 `src.delete`。跳过的项源被删、目标保留旧内容。源为目录时更严重：目录项只做 `dst.mkdir`，收尾 `src.delete(dir, isDir: true)` 把跳过的子文件一并递归删除。移动确认弹窗"仅在目标完整写入并校验后才删除源文件"此时是错误承诺。
- 修法：`_transferOne` 返回 transferred/skipped 结果，删源循环跳过 skipped 项；源目录仅在无子项被跳过时允许删除。UI 可同时禁止 move+skip 组合，但引擎层必须修（`lan_debug` 等非 UI 入口同样可达）。

### P0-2 【功能不可用】OSS 重命名对非 ASCII 文件名必然失败

- 位置：`lib/data/oss/oss_client.dart:144` —— `'x-oss-copy-source': '/${config.bucket}/$srcKey'` 未做 URL 编码。
- 问题：(1) dart:io header 值仅允许 Latin-1，中文/Emoji key 发送时直接抛底层异常；(2) 阿里云要求 copy-source 中对象名 URL 编码，空格/`?`/`#` 会被服务端误解析。copy 抛错在 delete 之前，源不会丢，但重命名完全不可用。
- 修法：`srcKey.split('/').map(Uri.encodeComponent).join('/')`，签名侧 CanonicalizedOSSHeaders 使用同一编码值。

### P0-3 【协议硬伤】BLE 分片帧超过 ATT 单次写入上限

- 位置：`lib/data/bluetooth/ble_protocol.dart:16,22`（负载 512 + 10 字节帧头 = 522 字节）；`lib/data/bluetooth/ble_client.dart:176-178`（未开 allowLongWrite）；`lib/data/bluetooth/ble_host.dart:179-184`（notify 同越界）。
- 问题：flutter_blue_plus 单次写入上限 `min(mtu-3, 512)`，ATT MTU 理论上限 517 → 最大 514 < 522；iOS 典型 MTU 185 更不行。任何 ≥ ~500 字节的 BLE 传输在第一个满载分片即失败。
- 修法：协商 MTU 后按 `min(mtu-3-10, 499)` 动态计算负载（或固定 480 并在 `requestMtu(517)` 失败时降档）；host notify 侧一并处理。

### P0-4 【协议缺陷】BLE host 读请求回调忽略 offset

- 位置：`lib/data/bluetooth/ble_host.dart:68-80`。
- 问题：ble_peripheral 的 ReadRequestCallback 带 `offset` 参数；中心端读超过 MTU-1 的长特征值会发起 Read Blob（offset>0），而回调一律从头返回 `_indexBytes` → 中心端拼出重复/错位 JSON。默认 MTU 23 时索引超过 22 字节（约 1-2 个文件）即不可读。
- 修法：按 offset 返回子串，越界返回空数组。

### P0-5 【debug 必崩】TransferRiver 在 initState 中调用 MediaQuery.of

- 位置：`lib/presentation/shores/transfer_river.dart:44` → `:54`。
- 问题：`initState` 期间 `dependOnInheritedWidgetOfExactType` 在 debug 构建抛 FlutterError。两岸布局（宽屏或 compact+两岸）下该组件是核心部件，debug 必红屏；release 不崩但属未定义行为。
- 修法：`initState` 只创建 `_flow`，首次 `_syncAnimation()` 移到 `didChangeDependencies()`；build 中的动画启停副作用（`:69-75`）一并收敛。

### P0-6 【静默失败】快捷送 pop 后复用已注销 context

- 位置：`lib/presentation/shores/quick_send_sheet.dart:90-99` 先 `Navigator.pop(context)` 再 `await showSendToDialog(context, …)`；被 `send_to.dart:50,128` 的 `if (!context.mounted) return false;` 拦截。
- 问题：sheet 退出动画结束后 context 即 unmounted。发文件靠竞态侥幸成功；发**目录**（TransferPlanner 需 IO）或任何慢路径必然 `!mounted` → **无任何提示地丢弃发送**，且 `recordRecentSend` 被跳过（"最近目标"永不更新）。
- 修法：sheet 以返回值带出 diskId，由调用方继续调 `showSendToDialog`（推荐）；或 pop 前保存 rootNavigator context。同款脆弱模式见 `transfer_sheet.dart:462-465`（"去修改密钥"），一并统一。

### P0-7 【数据不完整】FileListCubit 只取第一页，OSS 目录超 200 条静默截断

- 位置：`lib/presentation/file_list/file_list_cubit.dart:149-151`（丢弃 `page.nextToken`）；`OssDiskRepository.list` pageSize=200。
- 问题：OSS 任一前缀下对象+子前缀 >200 时，超出部分在 UI 不可见、不能多选/发送/删除，且无"还有更多"指示。TransferPlanner 与 TransferManager 均正确循环分页，仅 UI 层遗漏。
- 修法：`load` 内 do-while 聚合全部页（配合 `_loadGeneration` 检查），或实现分页加载。

### P0-8 【Android 12+ 必失败】BLE 运行时权限未申请

- 位置：`android/app/src/main/AndroidManifest.xml:9-11` 声明了 `BLUETOOTH_SCAN/CONNECT/ADVERTISE`（Android 12+ 均为 dangerous 运行时权限），但全 `lib/` 无申请代码，`pubspec.yaml` 无 permission_handler。flutter_blue_plus 不代申请。
- 问题：Android 12+ 真机开启蓝牙共享或扫描 → SecurityException 或扫描静默为空。这正是 PROGRESS 中"BLE 双机真机验证待做"的前置阻塞项。
- 修法：引入 `permission_handler`，开共享/扫描前申请三权限，拒绝时给设置引导。iOS 侧系统自动弹窗，Info.plist 已就绪。

### P0-9 【release 不可用】macOS Release entitlements 缺网络权限

- 位置：`macos/Runner/Release.entitlements` 仅声明 sandbox，无 `network.client`（OSS 全挂）、`network.server`（LAN 共享无法监听）、无文件访问 entitlement。对照 `DebugProfile.entitlements:11-16` 三项俱全。
- 修法：Release 至少补 `com.apple.security.network.client/server`；文件访问按 DESIGN §10 安全书签方案。

### P0-10 【脚本必败】iOS E2E 脚本首次轮询即静默退出

- 位置：`scripts/ios_android_lan_e2e.sh:53` —— `set -euo pipefail` 下 `((i++))` 在 i=0 时返回状态 1，`set -e` 直接终止。除非第一次 grep 命中（几乎不可能），第 4 步永远执行不到。
- 修法：`((i++))` 改 `i=$((i+1))`。

### P0-11 【取消语义破坏】move 删源循环无中断检查

- 位置：`lib/domain/transfer/transfer_manager.dart:104-117`。
- 问题：`_throwIfInterrupted` 只在项边界、每块和删源循环**之后**调用。pause/cancel 落在"最后一项写完"到删源结束的窗口内（远端盘删源是网络往返，窗口不小）：cancel 后源仍被删（移动实际完成，违背取消语义）；pause 后 resume 从头重传，读到已删源抛错被误标 partial。
- 修法：进入删源循环前及每次迭代开头调用 `_throwIfInterrupted`。

### P0-12 【状态误导】move 任务任何异常一律标 partial

- 位置：`lib/domain/transfer/transfer_manager.dart:134-147`。
- 问题：partial 语义应为"目标已完整写入、删源部分失败"（_SourceCleanupException 路径），但 catch-all 把**首项读取失败、目标写满**等同样标 partial，UI 文案误导用户去"清理"不存在的目标。
- 修法：记录执行阶段（是否有项写入成功 / 是否进入删源阶段），仅部分完成时标 partial，否则 failed。

---

## 三、P1 应尽快修复

| # | 位置 | 问题 | 修法 |
|---|---|---|---|
| 1 | `add_lan_disk_sheet.dart:100-104`、`add_cloud_disk_sheet.dart:105-116,144-149`、`share_host_sheet.dart:83-84` | async 等待后无 `mounted` 检查直接 setState；等待期间关闭面板即崩 | async gap 后先 `if (!mounted) return;` |
| 2 | `share_host_sheet.dart:97-105` | `_start` 无异常处理；49110/49111 端口占用时按钮永久转圈无提示（`_startBle` 同款） | try/catch 复位 `_busy` + SnackBar 失败原因 |
| 3 | `ble_host.dart:246-256,211-220`、`ble_client.dart:104-112` | 畸形分片下 `_chunks[i]!` 空断言崩溃；写完不比对字节数与 expectedSize，静默写入不完整文件 | 入库校验 totalChunks 一致且 seq<total；显式缺失检查；写完比对长度 |
| 4 | `lan_disk_repository.dart:71-84` | `stat()` 对不存在路径返回幻影条目（size: null）而非报错，存在性判断假阳性 | orElse 改抛异常，对齐 404 语义 |
| 5 | `disk_pane.dart:454-455,91-103` | 同盘拖目录到其自身子孙未拦截 → 目录被复制进自己内部 | 追加拒绝 `target.startsWith('${entry.path}/')` |
| 6 | `transfer_guards.dart` + `send_to.dart:129` + `network_status.dart:12-18` | 「仅 Wi-Fi / 蜂窝确认」对免流量的本地/LAN/蓝牙传输同样生效；手机热点拓扑（宿主上报 mobile）下 LAN 互传被误拦，违背 DESIGN §12.1「免流量」标注 | guard 增加 src/dst 盘类型参数，仅任一端为 OSS 时应用蜂窝策略 |
| 7 | `app_shell.dart:157-159` + `app_sidebar.dart:37` | 「共享本机」面板关闭后侧栏共享状态不刷新 | share 分支补 `if (mounted) setState(() {});` |
| 8 | `app_shell.dart:226-240` + `disk_dock.dart` | 宽屏「两岸」布局没有任何设置入口（导航死胡同，无法切回经典/改主题） | DiskDock 增加设置按钮 |
| 9 | `lan_server.dart:166-182` | Range 解析无校验：非数字 → 500；越界 → content-length 虚高、客户端挂起；不支持 `bytes=-N` | tryParse + clamp，非法 Range 返回 416 |
| 10 | `local_disk_repository.dart:58-59`、`lan_server.dart:145-146` | 目录列举遇损坏符号链接（指向已删除目标）整体失败，LAN 侧变 500 | 逐条 try/catch 跳过，或 `FileStat.stat(followLinks: false)` |
| 11 | `transfer_error_kind.dart:43-60` | 本地磁盘写满（errno 28/112）不归为 space，DESIGN §12.3 的容量引导失效 | 显式检测 FileSystemException |
| 12 | `file_ops.dart:98-120` | `_promptName` 的 TextEditingController 从不 dispose（每次新建/重命名泄漏） | `showDialog(...).whenComplete(controller.dispose)` |
| 13 | `update_checker.dart:36-38,63,70-75` | 缺 User-Agent → GitHub Release API 必然 403；远端版本无法解析时误报「已是最新」 | 加 UA 头；区分「无法比较」与「已最新」 |

---

## 四、P2 风险与隐患

### 传输引擎（domain）

| # | 位置 | 隐患 |
|---|---|---|
| R1 | `transfer_manager.dart` 全文 | **同目标路径并发任务未串行化**（DESIGN §7.3 未落地）：两任务并行 keepBoth 存在 TOCTOU，可同时定名同一路径互相覆盖；建议以 `(dstDiskId, dstParentPath)` 为键加锁 |
| R2 | `transfer_planner.dart:47-78` + `local_disk_repository.dart:58-60` | 本地符号链接环无防护：`stat()` 跟随链接，环（如 `a/link → ..`）导致 plan 无限递归直至 OOM；建议不跟随链接判定类型或 planner 记录已访问路径 |
| R3 | `transfer_manager.dart:268-281` | `retry()` 无状态守卫：对 running/paused 任务调用会与旧运行并跑；首行加 `if (t.isActive) return t;` |
| R4 | 同上 | partial move 重试非幂等（已删源读取失败 → 再次 partial）；需提供「仅重试删源」或重试前校验源完整性 |
| R5 | `transfer_manager.dart:295,35` | `dispose()` 后运行中任务 `_emit` 抛 StateError；当前无人调 dispose，影响未来 teardown |

### 网络与数据面（data）

| # | 位置 | 隐患 |
|---|---|---|
| R6 | `oss_client.dart:79-154`、`lan_disk_repository.dart:48-152` | **所有数据面请求无超时**：TCP 半开时挂起的读流永不产出，任务永久 running 且占住全局并发槽；统一加连接级+空闲级超时 |
| R7 | `ble_host.dart` 全文 | **BLE host 完全无鉴权**：任何附近中心端可读写删共享目录，DESIGN §5.6 要求访问密码；协议需加配对/口令帧，或先在 PROGRESS 明示红线 |
| R8 | `lan_server.dart:91-103` | 6 位数字令牌（约 20bit 熵）无失败计数/锁定，LAN 内可分钟级爆破；明文 HTTP 为已知取舍，但「无爆破防护」未见于任何文档 |
| R9 | `lan_server.dart:131-139,145,161-187` | 共享根内的符号链接可越出共享目录（`p.isWithin` 纯词法判断）；命中项应对真实路径再校验 |
| R10 | `disk_registry.dart:338-411` | `probe()` 索引竞态：await 期间删除盘 → `_disks[idx]` 写错对象；await 后用 id 重新定位 |
| R11 | `disk_registry.dart:37-39,73,88-89`、`disk_store.dart:49-58` | 启动对损坏/缺字段配置零容错：单条坏盘 → App 起不来；或全部盘回退空列表（用户视角"盘全丢了"）；逐盘 try/catch 标记离线 + 逐条容错解析 |
| R12 | `ble_session.dart`（单例） | 多蓝牙盘互抢同一连接；明示"同时仅一块蓝牙盘在线"或 registry 层串行化 |
| R13 | `ble_client.dart:131,152-156` + `ble_host.dart:236-240` | BLE 续传入口已预留但 host 协议不支持，接上即崩（WriteStart 清空接收状态）；启用续传前需协议加 resumeFrom 字段 |
| R14 | 多处 | 资源清理：`OssClient.close()` 无人调用；上传源订阅在请求失败后不取消（`oss_client.dart:116-121`、`lan_disk_repository.dart:113-118`）；BLE connect/scan 异常路径句柄丢失（`ble_client.dart:40-56`、`ble_scanner.dart:39-64`）；`LanServer.start` UDP 绑定失败不回滚 HTTP 服务 |
| R15 | `ble_chunk_pipeline.dart:26-37,89-104` | ACK 竞态：先 send 后 listen，早到的 ACK 被丢弃 → 偶发 8s 停顿重试；先订阅后发送。另 `receiveChunks` 是无调用方的死代码且 resumeFrom 预填空 payload 会静默产出残缺文件，建议删除 |
| R16 | `local_disk_repository.dart:120`、`lan_server.dart:200`、`core/atomic_file.dart:11` | Windows 不允许覆盖 rename → overwrite 策略在 Windows 必失败（DESIGN 目标平台含 Windows） |
| R17 | `ble_host.dart:163-167` | `_startRead` 全量 `readAsBytes` 无大小防护，超大文件被请求即 OOM |

### UI 与设置（presentation）

| # | 位置 | 隐患 |
|---|---|---|
| R18 | `shores_page.dart:46-65` + `app_shell.dart:163-196` | 删除盘后两岸卡在「盘不可用」死态（持久化的 shore id 不清理）；删盘时同步重置命中的 shore id 或回退到首个盘 |
| R19 | `settings_cubit.dart:153-168` | 持久化竞态：快速连续切换设置时旧值可能覆盖新值；写入串行化 |
| R20 | `quick_send_sheet.dart:253-265` | 快捷送「最近」目标未排除源盘与离线盘（选到源盘路径错位、选到离线盘入队即 failed） |
| R21 | `transfer_cubit.dart:28-31,64` | 1s 定时器无任务也空转（每秒全量重建，移动端耗电）；任务流更新也推速度样本导致「60 样本 ≠ 60 秒」 |
| R22 | `file_browser.dart:114-197` | 搜索框文本与 `cubit.query` 脱钩：切盘后输入框显示旧文本但已不过滤 |

### 平台与脚本

| # | 位置 | 隐患 |
|---|---|---|
| R23 | `AndroidManifest.xml:14` | 未设 `android:allowBackup="false"`：flutter_secure_storage 凭证换机恢复后不可读（插件官方建议关闭自动备份） |
| R24 | `scripts/lan_adb_e2e.sh:86,105` | `curl \| head` SIGPIPE 与 grep 无匹配在 pipefail 下中断脚本（补 `\|\| true`）；`mapfile` 依赖 bash≥4，与 macOS 自带 bash 3.2 不兼容 |
| R25 | `scripts/lan_probe.dart:2,11`、`scripts/ios_android_lan_e2e.sh:84,113` | 硬编码特定网段广播地址 `10.173.58.255` 入库，**违反 AGENTS.md「脚本不固化网络地址」**；改为运行时推导或必填参数 |
| R26 | `scripts/lan_adb_e2e.sh:8`、`ios_android_lan_e2e.sh:7`、`lib/core/lan_debug.dart:19` | debug 令牌 `000000` 三处硬编码，有漂移风险；建议脚本运行时从 logcat 解析（token 打印处 `lan_debug.dart:101-103` 也应脱敏） |
| R27 | `test/transfer_manager_test.dart:44-66,131-136` | 测试依赖真实墙钟时序，CI 高负载下有 flake 风险；用 Completer 闸门或 fakeAsync |
| R28 | 工程级 | ① `.gitignore` 未覆盖 `*.keystore/*.jks/key.properties/*.p12/.env*`；② 项目目录**不是 git 仓库**，所有「入库前检查」类规约无从落实；③ `ios/Info.plist:31-34` 声明了未实现的 Bonjour 服务 `_sdisk._tcp`（发现实为裸 UDP） |
| R29 | `scripts/lan_adb_e2e.sh:29,38-39` | 广播地址推导接口集合不一致且按 /24 硬算；应按 AGENTS.md 要求直接读 `ip -4 addr` 的 `brd` 字段 |
| R30 | `build/app/intermediates/merged_manifests/...` | 最后 APK 构建（6月30）早于 BLE 权限变更（7月14），「Android 构建通过」对当前源码不成立；需重跑 `flutter build apk --debug` 并检查合并清单中 BLUETOOTH_* 权限合并结果 |

---

## 五、改进建议

### 性能

1. `TransferManager._findEntry`（`transfer_manager.dart:163,190-209`）每项两次全量列父目录，N 个文件 O(N) 次 list（OSS 大目录还需翻页）；改用 `stat()` 或按父目录批量预取。
2. 进度事件每 chunk 广播 + 速度为全程平均：BLE 小块源每秒上百次全列表快照与 UI rebuild；manager 内按 100-200ms 节流并改滑动窗口速度。
3. `shores_page.dart:228-290` 外层 BlocBuilder 每秒 tick 重建整个两岸页（两个 DiskPane 的过滤+排序重跑）；`visible` 结果应在 emit 时算好缓存进状态，外层加 `buildWhen`。
4. `app.dart:46-56` 任意 SettingsState 变化重建整个 MaterialApp；`buildWhen` 只监听 themeMode/seedColor。
5. `disk_pane.dart:465-467` 每行 tile 重扫全表求 selectedEntries（O(n²)）；列表构建时算一次传入。
6. `ble_file_index.dart:11-29` 同步 IO 跑在 UI isolate；`local_disk_repository.dart:58-77` 串行 stat 大目录慢且无分页（DESIGN §3.10）。
7. `bluetooth_disk_repository.dart:114-122` BLE 写入全量缓冲 + 双份拷贝（50MB 文件峰值 ~100MB）。

### 正确性 / 健壮性

8. OSS 递归删除逐条 DELETE → 改用 DeleteMultipleObjects（单次 1000 个，`oss_disk_repository.dart:195-219`）。
9. PutObject 后比对响应 ETag（单块 = 内容 MD5）或 CRC64，呼应 DESIGN §6.3「写入并校验」（`oss_client.dart:105-129`）。
10. endpoint 未规范化：用户粘贴带协议前缀/空格/尾斜杠会拼出非法 host（`oss_config.dart:17`）。
11. OSS `_listCache` 只增不清、递归删除只失效两级；加过期清扫 + 按前缀失效。
12. `formatRelativeTime` 未来时间戳显示 "-1 天前"（`format.dart:54-56`）；`formatSize` 注释 KiB 标签 KB，宜统一。
13. `TransferItem.props` 漏续传字段（etag/ossUploadId/completedParts/lastAckedChunk），启用续传后 Equatable 判等失效（与 BUG-22 同类）。
14. `addLocalDisk` 不校验 rootPath 存在性；`sortOrder: _disks.length` 删除后易撞号。
15. 孤儿临时文件：崩溃后 `.part` / `.$pid.$seq.tmp` 残留无启动清理（DESIGN §7.2 对 .part 有明确要求）。

### 测试（当前 5 文件 14 用例）

按价值排序补测：

16. **move 模式零覆盖** ——「写目标→验证→删源、删源失败 → partial 保留源」是 DESIGN §6.3 最核心的正确性承诺，现有用例全是 copy。**最高优先级**，且应与本文件 P0-1/11/12 的修复同测。
17. 冲突策略 skip / overwrite 的实际效果无断言（keepBoth 已测）。
18. 并发上限 `_maxConcurrent = 3` 无测试；同目标路径锁（R1 修复后）需测试。
19. OSS 缓存：TTL 过期、写操作精确失效、显式刷新、IsTruncated 分页、HEAD 404 回退均无测试。
20. LAN `needsAuth=false` 跳过验证与旧发现包兼容路径无回归测试。
21. BLE 协议全部是对称 round-trip（encode/decode 同错也全绿）；补 golden byte 向量、乱序/缺片/空数据/超 512 拒绝。
22. `transfer_manager_test.dart:14` 用例名「retry restarts progress from zero」名不副实（从未观测归零中间态）；`_MemoryRepo.read` 忽略 offset/length，无法演练 Range。
23. `oss_directory_cache_test.dart:51` 的 `identical()` 断言耦合对象引用，改防御性拷贝即误失败；删之。
24. dev_dependencies 建议引入 `fake_async`、`mocktail`。

### 规约与一致性

25. **文档治理**：`NEW_PLAN.md` 位于根目录，违反 AGENTS.md「根目录仅 AGENTS.md/CLAUDE.md」；应移至 `docs/PLAN.md` 并修复相对链接、从 PROGRESS 互链（当前为孤儿文档）。
26. 硬编码色：`Colors.redAccent`/`Colors.green` 散布 8 处（file_ops、send_to、file_browser、app_shell、add_cloud/add_bluetooth_disk_sheet、transfer_sheet），破坏性按钮应统一 `colorScheme.error`；添加盘菜单图标色与 `DiskAvatar` 同语义两套色。
27. 小细节：`add_lan_disk_sheet.dart:34` 硬编码 `'49110'`（复用 `LanProtocol.httpPort`）；`lan_token_dialog.dart:101` `maxLength: 12` 与「6 位令牌」不符；`disk_pane.dart:46-47` `DiskPane.legacy` 死代码；`dual_pane.dart:104-119` 竖向把手缺 resize 光标。
28. UX 一致性：拖拽落盘成功后源 pane 不清选择，「拖入河中」按钮成功后清选择，两种发送路径应统一。
29. compact 断点 ≥2 盘强制竖向 DualPane（`app_shell.dart:284,342-348`）与 AGENTS.md「<600 单栏」表述不一致；若刻意决策应回写 AGENTS/DESIGN。
30. 平台显示名不一致：iOS「Sdisk」vs Android「闪传 SDisk」；`pubspec.yaml` description 与 web/ 模板残留 "A new Flutter project."。
31. iOS 无 BLE 后台模式：若「前台才共享」是设计取舍，建议在 DESIGN.md 写明，避免后续当作缺陷返工。

### 依赖（已核实，2026-07-17）

32. `cupertino_icons` 全代码 0 引用，可移除；`connectivity_plus` 7.2.0 → 7.3.0 可升。
33. **flutter_blue_plus 2.x 已改用付费商用许可**（15 人以上团队 + 构建期 license ping）：停留在 1.x 应作为显式决策记入文档；升 major 前必须评审许可。
34. `flutter_secure_storage` 10.3.1 已是最新；未来升 v11 前须确保数据先经 v10 迁移（当前已满足）。
35. Dart SDK 约束 `^3.11.5` 已覆盖 CVE-2026-27704（pub zip-slip，修于 3.11.0）；无需动作。
36. `analysis_options.yaml` 仅默认推荐集，可选加固 `strict-casts`/`strict-inference`。

---

## 六、建议修复批次

| 批次 | 内容 | 验证门禁 |
|---|---|---|
| **第一批：数据安全**（引擎层，改动小、收益最大） | P0-1、P0-11、P0-12、R3；同步补 move + skip/overwrite/partial 测试（§五-16/17） | `flutter test` 新用例通过；analyze 零问题 |
| **第二批：OSS 与 LAN 正确性** | P0-2（rename 编码）、P0-7（UI 分页）、P1-4（stat 幻影）、P1-9（Range）、P1-10（坏符号链接）、§五-9/10 | 中文名 rename 真桶验证；>200 条目录 UI 验证 |
| **第三批：UI 崩溃与死路** | P0-5、P0-6、P1-1、P1-2、P1-5、P1-7、P1-8、P1-12、R18、R20 | debug 构建两岸布局全流程手测 |
| **第四批：BLE 里程碑前置** | P0-3、P0-4、P1-3、P0-8（权限）、R7、R13、R15 | 双机真机验证（PROGRESS 待办） |
| **第五批：平台与工程** | P0-9、P0-10、R23-R30（脚本/备份/gitignore/git init/重跑 APK）、§五-25（NEW_PLAN 迁移） | 重跑 `flutter build apk --debug` 检查合并清单；E2E 脚本跑通 |
| **第六批：策略与体验** | P1-6（蜂窝 guard 误伤）、P1-11、P1-13、R1（同路径锁）、R6（超时）、R8/R9（LAN 加固）、性能与测试 backlog | 热点拓扑 LAN 互传回归 |

---

## 七、本次审查已核实无问题项（排除误报）

- LAN 协议常量与脚本/探测工具完全吻合（端口 49110/49111、发现包格式、令牌头）。
- 凭证卫生达标：OSS secret / LAN token 统一走 CredentialStore，无日志泄漏面。
- 发送入口严格收口 `showSendToDialog`，默认 copy+keepBoth，覆盖与移动均有二次确认；全库术语无「上传/下载」。
- 暂停/恢复/取消状态机在 BUG-03/12 修复后各交错时序推演收敛；SemVer 比较逐条符合规范。
- 签名/密钥无硬编码入库；debug intent 通道有 `kDebugMode` 门控；macOS Debug 关沙盒为有意声明。
- BUG_LIST.md 全部 22 项已修复且无回退。
