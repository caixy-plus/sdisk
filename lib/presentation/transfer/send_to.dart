import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/di.dart';
import '../../core/transfer_guards.dart';
import '../../data/disk/disk_registry.dart';
import '../../data/settings/settings_store.dart';
import '../settings/settings_cubit.dart';
import '../../domain/disk/disk.dart';
import '../../domain/disk/file_entry.dart';
import '../../domain/transfer/transfer_manager.dart';
import '../../domain/transfer/transfer_planner.dart';
import '../../domain/transfer/transfer_task.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';
import '../widgets/disk_avatar.dart';

/// 「发送到…」结果：入队传输 / 展开对面栏 / 取消。
class SendToOutcome {
  const SendToOutcome._({required this.enqueued, required this.openPeerPane});

  final bool enqueued;
  final bool openPeerPane;

  static const cancelled = SendToOutcome._(
    enqueued: false,
    openPeerPane: false,
  );
}

/// 「发送到…」入口（NEW_UI P1-7）：目标盘副标题 + 传输偏好校验。
Future<SendToOutcome> showSendToDialog(
  BuildContext context, {
  required String srcDiskId,
  required List<FileEntry> entries,
  String dstBaseDir = '/',
  String? fixedDstDiskId,
  bool showPeerPaneOption = false,
}) async {
  final registry = getIt<DiskRegistry>();
  final manager = getIt<TransferManager>();
  final settingsStore = getIt<SettingsStore>();

  if (entries.isEmpty) return SendToOutcome.cancelled;
  final hasDir = entries.any((e) => e.isDir);

  _SendChoice? result;
  if (fixedDstDiskId != null) {
    final disk = registry.disks.firstWhere((d) => d.id == fixedDstDiskId);
    result = _SendChoice(disk, TransferMode.copy, ConflictPolicy.keepBoth);
  } else {
    final targets = registry.disks.where((d) => d.id != srcDiskId).toList();
    result = await showModalBottomSheet<_SendChoice>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _SendToSheet(
        targets: targets,
        fileCount: entries.length,
        showPeerPaneOption: showPeerPaneOption,
      ),
    );
  }
  if (result == null) return SendToOutcome.cancelled;
  if (result.openPeerPane) {
    return const SendToOutcome._(enqueued: false, openPeerPane: true);
  }
  final choice = result;
  final disk = choice.disk!;
  if (!context.mounted) return SendToOutcome.cancelled;

  if (choice.conflictPolicy == ConflictPolicy.overwrite) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认覆盖'),
        content: const Text('目标中的同名文件将被永久覆盖，此操作不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认覆盖'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return SendToOutcome.cancelled;
  }

  if (choice.mode == TransferMode.move) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认移动'),
        content: Text(
          '将从【源盘】删除原文件，移动 ${entries.length} 项到「${disk.nickname}」。\n'
          '仅在目标完整写入并校验后才删除源文件。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认移动'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return SendToOutcome.cancelled;
  }

  if (hasDir && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('正在统计目录…'), duration: Duration(seconds: 1)),
    );
  }
  final srcRepo = registry.repoFor(srcDiskId);
  if (srcRepo == null) return SendToOutcome.cancelled;
  final List<TransferItem> items;
  try {
    items = await TransferPlanner(srcRepo).plan(entries, dstBaseDir);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('统计目录失败：$e')));
    }
    return SendToOutcome.cancelled;
  }
  if (items.isEmpty) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('没有可传输的条目')));
    }
    return SendToOutcome.cancelled;
  }

  final totalBytes = items.fold<int>(0, (s, it) => s + it.size);
  final settings = await settingsStore.load();
  if (!context.mounted) return SendToOutcome.cancelled;
  // P1-6：仅任一端为 OSS 时才应用蜂窝策略；盘类型取实际两端。
  final allowed = await guardTransferEnqueue(
    context,
    settings,
    totalBytes,
    srcType: srcRepo.disk.type,
    dstType: disk.type,
  );
  if (!allowed) return SendToOutcome.cancelled;

  final task = TransferTask(
    id: 't-${DateTime.now().microsecondsSinceEpoch}',
    srcDiskId: srcDiskId,
    dstDiskId: disk.id,
    mode: choice.mode,
    items: items,
    totalBytes: totalBytes,
    conflictPolicy: choice.conflictPolicy,
    createdAt: DateTime.now(),
  );
  manager.enqueue(task);

  final dstId = disk.id;
  final count = items.length;
  final nickname = disk.nickname;

  if (context.mounted) {
    try {
      await context.read<SettingsCubit>().recordRecentSend(dstId, count);
    } catch (_) {
      await settingsStore.recordRecentSend(dstId, count);
    }
  }

  if (context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('已加入传输：$count 个文件 → $nickname')));
  }
  return const SendToOutcome._(enqueued: true, openPeerPane: false);
}

class _SendChoice {
  final Disk? disk;
  final TransferMode mode;
  final ConflictPolicy conflictPolicy;
  final bool openPeerPane;

  _SendChoice(this.disk, this.mode, this.conflictPolicy) : openPeerPane = false;

  const _SendChoice.peerPane()
    : disk = null,
      mode = TransferMode.copy,
      conflictPolicy = ConflictPolicy.keepBoth,
      openPeerPane = true;
}

class _SendToSheet extends StatefulWidget {
  final List<Disk> targets;
  final int fileCount;
  final bool showPeerPaneOption;
  const _SendToSheet({
    required this.targets,
    required this.fileCount,
    this.showPeerPaneOption = false,
  });

  @override
  State<_SendToSheet> createState() => _SendToSheetState();
}

class _SendToSheetState extends State<_SendToSheet> {
  TransferMode _mode = TransferMode.copy;
  ConflictPolicy _conflictPolicy = ConflictPolicy.keepBoth;

  static String _diskSubtitle(Disk d) {
    switch (d.type) {
      case DiskType.oss:
        return 'OSS · 计费下行';
      case DiskType.lan:
        return '局域网 · 免流量';
      case DiskType.bluetooth:
        return '蓝牙 · 建议 <50MB';
      case DiskType.local:
        return '本机';
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return AuroraBackground(
      child: SafeArea(
        child: Padding(
          // 拖把由 bottomSheetTheme 的 showDragHandle 统一提供，不再自绘。
          padding: EdgeInsets.fromLTRB(
            AppDimens.sp4,
            AppDimens.sp2,
            AppDimens.sp4,
            AppDimens.sp4 + bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '发送 ${widget.fileCount} 个文件到…',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppDimens.sp3),
              SegmentedButton<TransferMode>(
                segments: const [
                  ButtonSegment(
                    value: TransferMode.copy,
                    icon: Icon(Icons.copy_rounded),
                    label: Text('复制'),
                  ),
                  ButtonSegment(
                    value: TransferMode.move,
                    icon: Icon(Icons.drive_file_move_rounded),
                    label: Text('移动'),
                  ),
                ],
                selected: {_mode},
                onSelectionChanged: (s) => setState(() => _mode = s.first),
              ),
              const SizedBox(height: AppDimens.sp3),
              DropdownButtonFormField<ConflictPolicy>(
                initialValue: _conflictPolicy,
                decoration: const InputDecoration(
                  labelText: '目标存在同名文件时',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(
                    value: ConflictPolicy.keepBoth,
                    child: Text('保留两份（推荐）'),
                  ),
                  DropdownMenuItem(
                    value: ConflictPolicy.skip,
                    child: Text('跳过同名文件'),
                  ),
                  DropdownMenuItem(
                    value: ConflictPolicy.overwrite,
                    child: Text('覆盖目标文件'),
                  ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _conflictPolicy = value);
                },
              ),
              const SizedBox(height: AppDimens.sp4),
              if (widget.targets.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(AppDimens.sp4),
                  child: Text(
                    '没有其它可用的目标盘。再添加一个盘试试。',
                    textAlign: TextAlign.center,
                  ),
                )
              else
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.42,
                  ),
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final d in widget.targets)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppDimens.sp2),
                          child: GlassPanel(
                            radius: AppDimens.radiusRow,
                            level: GlassLevel.surface,
                            onTap: d.online
                                ? () => Navigator.pop(
                                    context,
                                    _SendChoice(d, _mode, _conflictPolicy),
                                  )
                                : null,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppDimens.sp2,
                              vertical: AppDimens.sp2,
                            ),
                            child: Opacity(
                              opacity: d.online ? 1 : 0.5,
                              child: Row(
                                children: [
                                  DiskAvatar(type: d.type, size: 28),
                                  const SizedBox(width: AppDimens.sp2),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          d.nickname,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                        ),
                                        Text(
                                          d.online
                                              ? _diskSubtitle(d)
                                              : '离线 · 不可选',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: context.mutedInkColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right,
                                    size: 18,
                                    color: context.mutedInkColor,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      if (widget.showPeerPaneOption) ...[
                        const SizedBox(height: AppDimens.sp1),
                        // 设计稿：橙色虚线边框 + 橙淡底。
                        Material(
                          color: context.brandColor.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(
                            AppDimens.radiusRow,
                          ),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(
                              AppDimens.radiusRow,
                            ),
                            onTap: () => Navigator.pop(
                              context,
                              const _SendChoice.peerPane(),
                            ),
                            child: CustomPaint(
                              painter: _DashedRRectPainter(
                                color: context.brandColor.withValues(
                                  alpha: 0.55,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppDimens.sp2,
                                  vertical: AppDimens.sp2,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 28,
                                      height: 28,
                                      decoration: BoxDecoration(
                                        color: context.brandColor,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Icon(
                                        Icons.view_agenda_outlined,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: AppDimens.sp2),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text(
                                            '展开对面栏发送',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13,
                                            ),
                                          ),
                                          Text(
                                            '竖屏上下 / 横屏左右，拖到目标目录',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: context.mutedInkColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 「展开对面栏发送」行的橙色虚线圆角描边（设计稿 border:1px dashed orange-line）。
class _DashedRRectPainter extends CustomPainter {
  final Color color;

  const _DashedRRectPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const dash = 5.0;
    const gap = 3.0;
    final r = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(0.5),
      const Radius.circular(AppDimens.radiusRow),
    );
    final path = Path()..addRRect(r);
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = (dist + dash).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter old) => old.color != color;
}
