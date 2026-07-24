# NEW_UI：「SDisk 优化与重设计」落地方案

依据设计稿《SDisk 优化与重设计.pdf》（桌面版，2026-07）制定。设计稿包含两个方向：

- **1a 优化打磨版**：保留「东方纸墨 + 液态玻璃」气质，对现有界面精修——统一 8pt 间距节律、收敛玻璃噪音、强化信息层级与盘的方向语义、补齐搜索 / 视图切换 / 多选汇总。
- **1b 全新范式「两岸 · 传输河」**：把传输从浮层提到台前——双栏即首页，左右两「岸」之间是一条会流动的「传输河」，拖放即传；底部常驻「传输坞」。

结论：**分三阶段实施，P0（基础规范）→ P1（1a 全部界面）→ P2（1b 新范式，作为可切换的桌面首页布局）**。1a 是对现有组件的原位精修，风险低且其产出（卡片、任务卡、盘卡、图标体系）全部被 1b 复用，因此先做 1a。

每阶段完成门槛（AGENTS.md 完成门）：`flutter analyze` 零问题；`flutter build macos --debug` 通过；浅色 / 深色双主题目检；三断点（<600 / 600–1024 / >1024）目检；Android 改动需 `flutter build apk --debug` 装机验证。

---

## P0 · 设计基础规范（先行，约束后续所有 UI 改动）

### P0-1 间距与圆角令牌

新建 `lib/presentation/theme/dimens.dart`：

- 8pt 节律间距常量：`sp1=4, sp2=8, sp3=12, sp4=16, sp5=20, sp6=24, sp8=32`；全局替换现有散落的 `6/10/14` 等非节律值。
- 圆角梯度：小控件 12、卡片/行 16、面板 20、弹层 24（现状 12/14/16/22 混用，收敛为四档）。

### P0-2 玻璃收敛（`lib/presentation/theme/glass.dart`）

设计稿要求「收敛玻璃噪音」：

- `GlassPanel` 增加层级参数 `GlassLevel { surface, card, overlay }`：`surface` 不再叠加高光渐变（当前每张卡都有渐变高光，视觉噪），仅 `overlay` 保留 blur+高光；`card` 保留细边框与浅阴影。
- 选中态统一为：主题色 1.5px 边框 + 主题色 6–8% 填充（对齐设计稿橙色描边选中行）。
- 阴影减淡：blurRadius 22→16，offset y 10→6。
- 深浅双主题下重新核对边框/垫层对比度，保留现有「减少透明度」降级路径。

### P0-3 共享视觉组件

新建 `lib/presentation/widgets/`（供 1a/1b 复用）：

| 组件 | 说明 |
|---|---|
| `FileTypeIcon` | 按扩展名着色的圆角图标容器（PDF 红、图片 绿、视频 橙、音频 金、压缩包 紫、文件夹 主题金），替换 `file_browser.dart` / `disk_pane.dart` 内联 `_icon` 逻辑 |
| `DiskAvatar` | 盘类型图标 + 固定装饰色（`AppColors.ossBlue/lanTeal/btPurple/mutedInk`）圆角底 |
| `StatusDot` | 在线绿点 / 离线灰点，8px |
| `SectionLabel` | 侧栏「我的盘」、设置分节标题样式统一 |

### P0-4 相对时间格式

`lib/core/format.dart` 增加 `formatRelativeTime`：今天显示「昨天 16:20 / 14:05」，7 天内「N 天前」，其后「上周 / 具体日期」。列表元信息行统一用它（设计稿：`18.4 MB · 昨天 16:20`、`12 项 · 3 天前`）。

---

## P1 · 1a 优化打磨版（六组界面）

### P1-1 侧栏（`lib/presentation/shell/app_sidebar.dart`）

对照设计稿「桌面 · 主浏览界面」：

- 盘卡两行结构：**名称** + 副标题「类型 · 方向语义」，右侧 `StatusDot`。副标题文案规则：
  - 本地：`本机`
  - OSS：`阿里云 OSS · <bucket 昵称>`
  - LAN：`局域网 · 我连入 ↘`（客户端）/ `局域网 · 共享中 ↗`（本机共享，来自 `LanServer` 状态）
  - 蓝牙（占位）：`蓝牙通道 · 我连入 ↘`
- 离线态：整卡降透明度、副标题改「离线 · 轻点重连」，点按触发 `repo.probe()` 重连而非切盘。
- 选中态用 P0-2 的统一橙边样式；移除按钮收进长按/右键菜单，避免每卡常驻关闭图标（设计稿盘卡无删除按钮）。
- 底部「+ 添加盘」「设置」按钮按设计稿样式（加号用主题色）。

数据配套：`Disk.online` 已存在；需在 `DiskRegistry` 暴露 `Future<bool> probe(String diskId)` 并在 UI 侧栏挂接（`lib/data/disk/disk_registry.dart`）。

### P1-2 主浏览工具栏与文件列表（`lib/presentation/file_list/file_browser.dart`）

- **面包屑**：现在只显示纯路径文本。改为「← 返回 + 盘名 › 段1 › 段2」可点击分段（点段跳转 `cubit.load`），盘名前带 `DiskAvatar` 小图标。
- **搜索框**：`FileListCubit.search()` 已实现但无 UI。工具栏右侧加"搜索当前文件夹"输入框（桌面常驻，Compact 折叠为图标展开）。
- **视图切换**：列表 / 网格两档（设计稿工具栏最右的视图按钮；网格是设计稿明确的补齐项）。新建 `_FileGrid`：缩略图标 + 名称 + 元信息，网格态持久到 `FileListState.viewMode`。
- **文件行**：换 `FileTypeIcon`；元信息行用 `formatRelativeTime`；多选态圆形勾选框（选中橙色实心勾），选中行整卡橙边。
- 排序 / 隐藏文件 / 新建文件夹 / 刷新按钮保留，收进「排序」和「更多」两个下拉，减少工具栏图标数量（设计稿工具栏仅 搜索+排序+视图 三个控件；新建文件夹入口移到列表右键/空白菜单与「更多」菜单）。
- **多选汇总条**：`已选 N 项 · <合计大小>`（新增合计大小，由选中 entries 求和）+ 「删除」+ 主按钮「发送」。样式为底部悬浮橙边胶囊条（对齐设计稿）。

`FileListState` 增量：`viewMode` 字段；不改动数据层。

> 适配决策：设计稿文件夹行显示「12 项 · 3 天前」。各 `DiskRepository` 拿子项计数需额外 list 请求（OSS 上昂贵），**不实现子项计数**，文件夹元信息只显示相对时间。

### P1-3 双栏互传（`lib/presentation/file_list/dual_pane.dart`、`disk_pane.dart`）

对照「桌面 · 双栏跨盘互传」：

- 栏头改为**盘选择器卡**：`DiskAvatar` + 盘名 + 副标题「类型 · 当前路径」+ 下拉箭头（替换现有裸 `DropdownButton`），附排序按钮。
- 拖拽反馈三态补齐：
  - 源行拖起：原行半透明 + 副标题显示「拖拽中」；
  - 拖影：文件卡缩影 + 右上角数量角标（`Badge`），显示「复制 · 109 MB」副行；
  - 落点：文件夹/整栏高亮改为**橙色虚线边框 + 「松手复制到此」标签**（`DragTarget.builder` 中叠加提示文案），替换现有纯色边框。
- 中缝加把手视觉（`⋮⋮`），后续可扩展为可调分栏宽度（本期仅视觉）。
- 底部提示行：目标为 OSS 时显示「OSS 下行计费 · 复制默认，不删源」信息条（读 `DiskCapabilities`/盘类型判断）。

### P1-4 传输管理浮层（`lib/presentation/transfer/transfer_sheet.dart` + 领域配套）

对照「传输管理浮层」，任务卡按状态分型：

- **汇总条**：`N 项进行中 · 共 M 项 · <聚合速度>`；聚合速度 = 活动任务 `speed` 求和，`TransferCubit` 暴露 `aggregateSpeed`。
- **进行中卡**：文件名 + 暂停/取消，第二行「源盘名 → 目标盘名」（由 `srcDiskId/dstDiskId` 经 `DiskRegistry` 反查昵称），进度条 + `8.4 MB/s · 剩余 12 秒 · 62%`。
- **蓝牙通道卡**（样式先行，BLE 里程碑后接数据）：通道徽标「蓝牙 · 强」，副文案「分片传输中 · 等待对端确认…」。本期仅当 `dstDisk.type == bluetooth` 时套用此样式。
- **错误卡（可操作错误引导，本期重点）**：红调卡片 + 分类错误文案 + **行动按钮**：
  - 需要领域层配套：`TransferTask` 增加 `errorKind`（`auth / network / conflict / space / unknown`），`TransferManager` 在捕获 `OssException` 等异常时分类写入（保留原始 message，遵守「保留可操作的 OSS 错误分类」约定）。
  - UI 按 `errorKind` 渲染按钮：`auth` →「去修改密钥」（打开对应盘的凭证编辑，见 P1-5）；`network` →「重试」；其余显示重试。
- **已完成卡**：绿勾 + `已完成 · 4.2 MB → 客厅 Mac mini`。
- 排序：进行中 → 失败 → 已完成（失败前置，比现状 active/done 两段更符合设计稿）。

### P1-5 添加盘 · 阿里云 OSS（`lib/presentation/disk/add_cloud_disk_sheet.dart`）

- 顶部安全提示条：「建议用 RAM 子账号 + 仅目标 Bucket 的最小授权，避免主账号密钥风险。」
- 字段带示例占位：昵称「例如：我的备份盘」、Endpoint「oss-cn-hangzhou.aliyuncs.com」；Bucket 与 AccessKey ID 字段右上角「如何获取?」链接（`url_launcher` 打开阿里云官方文档对应页）。
- AccessKey Secret 密文输入；测试连接成功后显示内联绿勾「连接成功，鉴权通过」，「添加」主按钮高亮（未测试通过前仍可添加，但样式弱化）。
- **凭证编辑模式**：支持传入已有 `diskId` 打开（字段预填、Secret 留空表示不改），供 P1-4 错误卡「去修改密钥」跳转。需要 `DiskRegistry` 提供更新 OSS 凭证的入口（更新 `CredentialStore` + `_rebuildRepo`）。

### P1-6 设置（`lib/presentation/settings/settings_sheet.dart` + `settings_store.dart`）

- 现有 外观 / 主题色 / 关于 三节保留（主题色 6 预设已与设计稿一致）。
- 新增「传输偏好」节：
  - 「仅 Wi-Fi 传输」开关，副文案「避免蜂窝流量与 OSS 下行费用」；
  - 「移动网络前确认」开关，副文案「走流量前弹窗提示预估用量」。
- `AppSettings` 增加 `wifiOnlyTransfer`、`confirmOnCellular` 字段并持久化。
- 生效逻辑：入队前检查（`showSendToDialog` 处）——依赖 `connectivity_plus`；仅 Android/iOS 生效，桌面端隐藏该节或置灰注明「仅移动端」。确认弹窗内容为任务预估字节数。

### P1-7 手机竖屏（Compact 断点，`app_shell.dart` / `send_to.dart`）

- AppBar：汉堡 + 盘名主标题 + 当前路径副标题；右侧传输图标角标沿用。
- 顶部搜索框（同 P1-2）。
- 「发送到…」底部弹层精修：标题「发送 N 个文件到…」、复制/移动分段（已有）、同名策略下拉（已有）、**目标盘列表加副标题**：OSS →「OSS · 计费下行」、LAN →「局域网 · 免流量」、蓝牙 →「蓝牙 · 建议 <50MB」、本地 →「本机」。
- 传输页样式复用 P1-4 任务卡。

---

## P2 · 1b「两岸 · 传输河」新范式

作为**新增桌面首页布局模式**实现，不推倒 1a 成果：设置「外观」节增加「首页布局：经典 / 两岸」，`>1024` 断点按设置渲染；验证稳定后再考虑默认切换。移动端「两岸」同理由设置控制（上下两岸布局）。

新目录 `lib/presentation/shores/`：

### P2-1 盘坞（`disk_dock.dart`）

顶栏：品牌图标 + 全部盘的芯片列（`DiskAvatar` 小图 + 名称 + 在线点），当前左右岸的芯片带「左岸 / 右岸」标签；点芯片弹出「设为左岸 / 设为右岸」；末尾「+ 挂载盘」（复用现有 `_addDisk` 流程）与 ⚡ 快捷送按钮。

### P2-2 两岸双栏（`shores_page.dart`）

- 左栏标签「↑ 左岸 · 源」、右栏「↓ 右岸 · 目标」，栏体复用 `DiskPane`（P1-3 精修版，需把盘选择器替换为受盘坞控制的受控模式——`DiskPane` 增加 `controller` 或提升 diskId 状态到 `ShoresPage`）。
- 栏底选择汇总条：`已选 N 项 · <大小>` + 「拖入河中 →」按钮（点击等价于把选中项发往对岸当前目录，走 `showSendToDialog` 预填目标）。
- 右岸列表顶部渲染**在途写入幽灵行**：`TransferCubit` 过滤 `dstDiskId == 右岸盘 && 目标目录 == 当前目录` 的 running 任务，显示「正在写入 · 62%」。
- 底部信息行：「OSS 下行计费 · 复制默认，不删源」。

### P2-3 传输河（`transfer_river.dart`）

两栏中间 88–120px 竖向通道：

- 顶部徽标「传输河 · N 在途」。
- 在途 >0 时播放流动动画（虚线/粒子沿源→目标方向平移；`AnimationController` + `CustomPainter`，尊重 `MediaQuery.disableAnimations`）。
- 整条河是 `DragTarget<DragPayload>`：拖入 = 发送到对岸当前目录（自动判定源在哪岸、目标为另一岸），落点高亮 + 向下箭头。

### P2-4 传输坞（`transfer_dock.dart`）

底部常驻条：

- 左：波浪图标 + 「传输坞 · N 项在途」+ 「今日已传 X 项 · Y GB」。
- 中：实时速度条形图（sparkline）+ `9.1 MB/s`。
- 右：「全部暂停 / 全部继续」。
- 点击展开完整传输浮层（复用 P1-4）。

领域配套（`lib/domain/transfer/transfer_manager.dart` 或新 `lib/data/stats/transfer_stats_store.dart`）：

- **速度采样**：每秒把聚合速度写入定长环形缓冲（最近 30–60s），供条形图订阅；放在 presentation 层的 `TransferCubit` 即可，不污染领域层。
- **今日统计**：`TransferManager` 任务完成事件累计「当日完成项数 / 字节数」，按本地日界持久化（`stats.json`，复用 `atomic_file.dart`）。

### P2-5 快捷送（`quick_send_sheet.dart`）

- 桌面 `⌘K`（`Shortcuts`/`CallbackShortcuts` 挂在 `ShoresPage`；Windows/Linux 映射 `Ctrl+K`），移动端为工具栏 ⚡ 按钮。
- 面板：当前选中文件名摘要 + 「送往这些盘」列表（默认高亮上次目标，`↵ 复制` 直达）+ 「最近」行（`上次: 2 项 → 客厅 Mac mini`）。
- 最近目标持久化：`AppSettings` 增加 `recentSendTargets`（盘 id 列表，去重取前 3）。

### P2-6 手机竖屏两岸

Compact 断点 + 两岸模式：上岸（源盘文件列表，顶部盘芯片切换）/ 中间横向传输河（向下箭头落点，多选后点击即送对岸）/ 下岸（目标盘列表）。传输坞为底部可展开面板（大号速度数字 + 条形图 + 任务行）。手机端空态 / 离线态细化按设计稿「试试下一步」提示留待 P2 收尾迭代。

---

## 数据 / 领域层配套改动汇总

| 改动 | 位置 | 服务于 |
|---|---|---|
| `probe(diskId)` 重连入口 | `data/disk/disk_registry.dart` | P1-1 离线轻点重连 |
| `errorKind` 错误分类 | `domain/transfer/transfer_task.dart`、`transfer_manager.dart` | P1-4 可操作错误引导 |
| OSS 凭证更新入口 | `disk_registry.dart` + `credential_store.dart` | P1-5 去修改密钥 |
| `AppSettings` 扩展（传输偏好、首页布局、最近目标、视图模式可选） | `data/settings/settings_store.dart` | P1-6 / P2-5 |
| 聚合速度 + 速度采样环形缓冲 | `presentation/transfer/transfer_cubit.dart` | P1-4 / P2-4 |
| 当日传输统计持久化 | 新 `data/stats/transfer_stats_store.dart` | P2-4 |

架构约束不变：传输业务规则留在 domain；Cubit 只做投影；所有发送入口继续汇聚 `showSendToDialog`（传输河 / 拖入河中 / 快捷送都是它的预填调用）。

## 新增依赖

| 包 | 用途 | 阶段 |
|---|---|---|
| `connectivity_plus` | 仅 Wi-Fi / 蜂窝确认 | P1-6 |
| `url_launcher` | 「如何获取?」打开阿里云文档 | P1-5 |

（均为常规跨平台包；添加后跑 macOS/Android 双端构建确认。）

## 设计稿适配决策（偏离点记录）

1. 文件夹「12 项」子项计数不做（OSS 代价高），只显示相对时间。
2. 蓝牙任务卡（信号强度徽标、分片确认文案）本期只落样式与数据槽位，真实数据等 BLE 通道里程碑。
3. 设计稿手机「发送到…」的 iPhone 15 蓝牙目标为示意；实际列表以 `DiskRegistry` 现存盘为准。
4. 1b 不替换 1a，作为布局模式共存；避免把唯一首页押在未经真机验证的新范式上。
5. 「仅 Wi-Fi 传输」在桌面端无意义，隐藏或置灰。

## 里程碑与验证

| 里程碑 | 内容 | 验证 |
|---|---|---|
| M0 | P0 全部 + 回归现有页面 | analyze / macOS build / 双主题目检 |
| M1 | P1-1 侧栏 + P1-2 主浏览（搜索、面包屑、网格、多选汇总） | 同上 + 三断点目检 |
| M2 | P1-3 双栏拖拽 + P1-4 传输浮层（含错误分类链路） | macOS 双栏拖拽实测；构造 403 验证「去修改密钥」跳转 |
| M3 | P1-5 添加盘 + P1-6 设置 + P1-7 手机竖屏 | APK 装机验证移动流程；OSS 测试连接实测 |
| M4 | P2-1..4 两岸 + 传输河 + 传输坞（桌面） | macOS 实测拖入河中 / 在途动画 / 统计持久化跨重启 |
| M5 | P2-5 快捷送 + P2-6 手机两岸 + 空/离线态打磨 | ⌘K 实测；APK 装机验证 |

每个里程碑收尾：`dart format lib/`、`flutter analyze` 零问题，并在 `docs/PROGRESS.md` 追加状态。
