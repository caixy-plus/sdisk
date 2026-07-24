# SDisk 缺陷核查与处置记录

> 本文是 2026-07-02 代码审查的归档记录，不是当前待办清单。当前状态与后续工作以 [PROGRESS.md](PROGRESS.md) 为准。

## 核查结论

原报告列出 22 项，其中 17 项成立，4 项需要修正定性，1 项（OSS 在合规响应下缺少 `NextMarker`）不能证明为已发生的运行期缺陷。此次已修复所有能在当前实现范围内落地的项目。

需要修正的原结论：

- 重启恢复时不只是云盘和 LAN 盘，已持久化的默认本机盘也会被恢复为离线状态。
- OSS ListObjects 在 `IsTruncated=true` 时按协议应返回 `NextMarker`。客户端不再猜测回退游标，缺失时明确报告响应格式错误。
- 移动任务目标写完、删源失败后使用 `partial` 符合设计；原问题是多项删源可能部分成功，而 UI 错称“未删源”。
- 更新源占位符属于未配置功能；版本比较不符合 SemVer 才是逻辑缺陷。
- OSS rename 的 copy+delete 本来就声明为非原子；需要修复的是部分成功后的提示与缓存一致性。

## 已完成处置

| 原编号 | 处置 |
|---|---|
| BUG-01 | 重试归零进度、速度和 ETA；测试覆盖失败后重试不会超过 100%。 |
| BUG-02 | Repository 重建时将实际在线副本同步写回盘列表；缺失 OSS 凭证和未实现蓝牙保持离线。 |
| BUG-03 / 12 | 运行流逐块检查暂停/取消；状态不再被 completed 覆盖；增加继续入口，并避免旧流与恢复任务并跑。当前恢复从头安全重传，持久化断点续传仍是后续能力。 |
| BUG-04 | 批量删除逐项收集结果；无论部分失败与否都清选择并刷新，提示成功/失败数量和失败路径。 |
| BUG-05 | 仅使用服务端 `NextMarker`；截断响应缺少游标时显式失败，递归删除同样处理。 |
| BUG-06 | 新增同目录临时文件加原子替换工具，DiskStore 与 SettingsStore 共用。 |
| BUG-07 | TransferManager 实现 overwrite/skip/keepBoth/ask；发送 UI 默认安全的“保留两份”，覆盖需再次确认。 |
| BUG-08 | TransferPlanner 输出目录传输项，空目录会在目标端创建。 |
| BUG-09 | 本地和 LAN 写入临时文件使用唯一后缀，避免同目标并发共用 `.part`。 |
| BUG-10 | FileListCubit 使用加载代次，过期目录响应不能覆盖新导航。 |
| BUG-11 | 双栏目录可拖拽；长按支持多选，拖动已选条目会携带整组。 |
| BUG-13 | 多项删源逆序执行并收集全部失败；partial 明确显示目标已写完和具体残留源路径。 |
| BUG-14 / 15 | 不透明无障碍降级同时覆盖玻璃面板与 Aurora 背景；Flutter 无原生“减少透明度”时使用 accessibleNavigation/highContrast 信号。 |
| BUG-16 | “发送到…”取消时保留选择，仅成功入队后清空。 |
| BUG-17 | 更新地址改为 `--dart-define=SDISK_UPDATE_URL=...` 注入；未配置时不再谎称最新；版本比较按 SemVer（含预发布标识）执行。 |
| BUG-18 | OSS `serverThumbnail` 改为 false，与当前实现一致。 |
| BUG-19 | OSS copy 成功但删源失败时失效两侧缓存，并明确提示目标已复制、源待清理。 |
| BUG-20 | LAN 能力注释改为自定义 HTTP 文件 API，不再称 WebDAV。设计文档中的 WebDAV 是目标架构，当前实现状态见 PROGRESS。 |
| BUG-21 | 已更正：共享端默认生成连接码，也可主动开启“跳过验证”；只有明确广播 `needsAuth=false` 时客户端才直连。发现包缺失该字段仍按需要鉴权处理。 |
| BUG-22 | `FileEntry.props` 补入 `mime` 与 `storageClass`。 |

## 自动验证

- `flutter analyze`：No issues found。
- `flutter test`：6 个测试通过。
- 新增状态机测试覆盖：重试进度、运行中取消、暂停恢复竞态、keepBoth、空目录规划。
