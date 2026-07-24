import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/di.dart';
import '../../core/format.dart';
import '../../data/disk/disk_registry.dart';
import '../../domain/disk/disk.dart';
import '../../domain/disk/file_entry.dart';
import '../../domain/transfer/transfer_error_kind.dart';
import '../../domain/transfer/transfer_task.dart';
import '../disk/add_cloud_disk_sheet.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';
import '../widgets/file_type_icon.dart';
import 'transfer_cubit.dart';

/// 文件传输管理浮层（NEW_UI P1-4）。sheet-title 汇总行 + 设计稿 task-card 列表。
void showTransferSheet(BuildContext context) {
  final cubit = context.read<TransferCubit>();
  showModalBottomSheet(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => BlocProvider.value(
      value: cubit,
      child: const FractionallySizedBox(
        heightFactor: 0.65,
        child: _TransferSheet(),
      ),
    ),
  );
}

/// 设计稿 `.task-card`：描边扁平卡（error 变体为错误色描边 + 淡底）。
BoxDecoration _taskCardDecoration(ColorScheme scheme, {bool error = false}) {
  return BoxDecoration(
    color: error
        ? scheme.errorContainer.withValues(alpha: 0.35)
        : Colors.transparent,
    borderRadius: BorderRadius.circular(AppDimens.radiusRow),
    border: Border.all(
      color: error
          ? scheme.error.withValues(alpha: 0.45)
          : scheme.outline.withValues(alpha: 0.8),
    ),
  );
}

class _TransferSheet extends StatelessWidget {
  const _TransferSheet();

  @override
  Widget build(BuildContext context) {
    return AuroraBackground(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppDimens.sp3,
          AppDimens.sp1,
          AppDimens.sp3,
          AppDimens.sp3,
        ),
        child: BlocBuilder<TransferCubit, List<TransferTask>>(
          builder: (context, tasks) {
            final cubit = context.read<TransferCubit>();
            final active = tasks.where((t) => t.isActive).toList();
            final failed = tasks
                .where(
                  (t) =>
                      t.state == TransferState.failed ||
                      t.state == TransferState.partial,
                )
                .toList();
            final done = tasks
                .where(
                  (t) =>
                      t.state == TransferState.completed ||
                      t.state == TransferState.canceled,
                )
                .toList();
            final ordered = [...active, ...failed, ...done];
            final speed = cubit.aggregateSpeed;

            final String? sub;
            if (tasks.isEmpty) {
              sub = null;
            } else if (active.isNotEmpty) {
              sub =
                  '共 ${tasks.length} 项'
                  '${speed > 0 ? ' · ${formatSpeed(speed)}' : ''}';
            } else {
              sub = '全部结束';
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            tasks.isEmpty ? '传输' : '传输 · ${active.length} 项进行中',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          if (sub != null)
                            Text(
                              sub,
                              style: TextStyle(
                                fontSize: 11,
                                color: context.mutedInkColor,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (done.isNotEmpty)
                      TextButton(
                        onPressed: cubit.clearFinished,
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          textStyle: const TextStyle(fontSize: 11),
                        ),
                        child: const Text('清除已完成'),
                      ),
                  ],
                ),
                const SizedBox(height: AppDimens.sp2),
                Expanded(
                  child: tasks.isEmpty
                      ? Center(
                          child: Text(
                            '暂无传输任务\n从文件列表「发送到…」开始',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              color: context.mutedInkColor,
                              height: 1.7,
                            ),
                          ),
                        )
                      : ListView(
                          children: [
                            for (final t in ordered)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: _TaskCard(task: t, cubit: cubit),
                              ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  final TransferTask task;
  final TransferCubit cubit;

  const _TaskCard({required this.task, required this.cubit});

  DiskRegistry get _registry => getIt<DiskRegistry>();

  String _diskName(String id) {
    try {
      return _registry.disks.firstWhere((d) => d.id == id).nickname;
    } catch (_) {
      return id;
    }
  }

  Disk? _disk(String id) {
    try {
      return _registry.disks.firstWhere((d) => d.id == id);
    } catch (_) {
      return null;
    }
  }

  String get _fileLabel {
    if (task.items.isEmpty) return '(空)';
    final first = task.items.first.dstPath.split('/').last;
    return task.items.length > 1 ? '$first 等 ${task.items.length} 项' : first;
  }

  String get _routeLabel =>
      '${_diskName(task.srcDiskId)} → ${_diskName(task.dstDiskId)}';

  /// 任务卡左侧 28px 图标：按首个传输项文件名扩展名着色（设计稿 `.ftype`）。
  FileEntry get _iconEntry {
    final item = task.items.isEmpty ? null : task.items.first;
    final path = item?.dstPath ?? '/';
    return FileEntry(
      diskId: task.dstDiskId,
      path: path,
      name: item == null ? '文件' : path.split('/').last,
      isDir: item?.isDirectory ?? false,
    );
  }

  String? _ossDiskToEdit() {
    final dst = _disk(task.dstDiskId);
    if (dst?.type == DiskType.oss) return dst!.id;
    final src = _disk(task.srcDiskId);
    if (src?.type == DiskType.oss) return src!.id;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (task.state == TransferState.failed ||
        task.state == TransferState.partial) {
      return _ErrorCard(
        task: task,
        cubit: cubit,
        fileLabel: _fileLabel,
        routeLabel: _routeLabel,
        iconEntry: _iconEntry,
        ossDiskId: _ossDiskToEdit(),
      );
    }
    if (task.state == TransferState.completed) {
      return _CompletedCard(
        task: task,
        dstName: _diskName(task.dstDiskId),
        iconEntry: _iconEntry,
      );
    }
    if (_disk(task.dstDiskId)?.type == DiskType.bluetooth) {
      return _BluetoothCard(
        task: task,
        cubit: cubit,
        fileLabel: _fileLabel,
        routeLabel: _routeLabel,
      );
    }
    return _RunningCard(
      task: task,
      cubit: cubit,
      fileLabel: _fileLabel,
      routeLabel: _routeLabel,
      iconEntry: _iconEntry,
    );
  }
}

/// 设计稿 `.task-actions .tool`：24px 高描边文字小按钮。
class _MiniButton extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const _MiniButton(this.label, {required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 24,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: Size.zero,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
          textStyle: const TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
          side: BorderSide(color: Theme.of(context).colorScheme.outline),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        ),
        child: Text(label),
      ),
    );
  }
}

class _RunningCard extends StatelessWidget {
  final TransferTask task;
  final TransferCubit cubit;
  final String fileLabel;
  final String routeLabel;
  final FileEntry iconEntry;

  const _RunningCard({
    required this.task,
    required this.cubit,
    required this.fileLabel,
    required this.routeLabel,
    required this.iconEntry,
  });

  /// 设计稿：排队卡不渲染进度条；进行中 / 已暂停显示 3px 进度条。
  bool get _showBar =>
      task.state == TransferState.running || task.state == TransferState.paused;

  String get _statusLine {
    final pct = (task.progress * 100).toStringAsFixed(0);
    switch (task.state) {
      case TransferState.running:
        final eta = formatEta(task.etaSec);
        final etaPart = eta.isEmpty ? '' : ' · 剩余 $eta';
        return '$routeLabel · ${formatSpeed(task.speed)}$etaPart · $pct%';
      case TransferState.paused:
        return '$routeLabel · 已暂停 $pct%';
      case TransferState.queued:
        return '$routeLabel · 排队中';
      default:
        return routeLabel;
    }
  }

  List<Widget> _actions() {
    final widgets = <Widget>[];
    if (task.state == TransferState.running) {
      widgets.add(_MiniButton('暂停', onPressed: () => cubit.pause(task.id)));
    }
    if (task.state == TransferState.paused) {
      widgets.add(_MiniButton('继续', onPressed: () => cubit.resume(task.id)));
    }
    if (task.isActive) {
      widgets.add(_MiniButton('取消', onPressed: () => cubit.cancel(task.id)));
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final actions = _actions();
    return Container(
      decoration: _taskCardDecoration(scheme),
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.sp2,
        vertical: 9,
      ),
      child: Row(
        children: [
          FileTypeIcon(entry: iconEntry, size: 28),
          const SizedBox(width: AppDimens.sp2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                Text(
                  _statusLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
                if (_showBar)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value:
                            task.state == TransferState.running &&
                                task.progress == 0
                            ? null
                            : task.progress,
                        minHeight: 3,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(width: AppDimens.sp2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < actions.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  actions[i],
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _BluetoothCard extends StatelessWidget {
  final TransferTask task;
  final TransferCubit cubit;
  final String fileLabel;
  final String routeLabel;

  const _BluetoothCard({
    required this.task,
    required this.cubit,
    required this.fileLabel,
    required this.routeLabel,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: _taskCardDecoration(scheme),
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.sp2,
        vertical: 9,
      ),
      child: Row(
        children: [
          // 蓝牙专属卡保留通道徽标（替代 FileTypeIcon）。
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimens.sp2,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: AppColors.btPurple.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(AppDimens.sp1),
            ),
            child: const Text(
              '蓝牙 · 强',
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: AppDimens.sp2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fileLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                  ),
                ),
                Text(
                  '分片传输中 · 等待对端确认…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
                Text(
                  routeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                    height: 1.3,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: task.progress > 0 ? task.progress : null,
                      minHeight: 3,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (task.isActive) ...[
            const SizedBox(width: AppDimens.sp2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (task.state == TransferState.running) ...[
                  _MiniButton('暂停', onPressed: () => cubit.pause(task.id)),
                  const SizedBox(width: 4),
                ],
                _MiniButton('取消', onPressed: () => cubit.cancel(task.id)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 设计稿 `.task-card.done`：整体 0.75 淡化 + 末尾 ✓。
class _CompletedCard extends StatelessWidget {
  final TransferTask task;
  final String dstName;
  final FileEntry iconEntry;

  const _CompletedCard({
    required this.task,
    required this.dstName,
    required this.iconEntry,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Opacity(
      opacity: 0.75,
      child: Container(
        decoration: _taskCardDecoration(scheme),
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimens.sp2,
          vertical: 9,
        ),
        child: Row(
          children: [
            FileTypeIcon(entry: iconEntry, size: 28),
            const SizedBox(width: AppDimens.sp2),
            Expanded(
              child: Text(
                '已完成 · ${formatSize(task.totalBytes)} → $dstName',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const Icon(Icons.check_rounded, color: AppColors.jade, size: 18),
          ],
        ),
      ),
    );
  }
}

/// 设计稿 `.task-card.error`：错误色描边 + 淡底，保留错误分类引导操作。
class _ErrorCard extends StatelessWidget {
  final TransferTask task;
  final TransferCubit cubit;
  final String fileLabel;
  final String routeLabel;
  final FileEntry iconEntry;
  final String? ossDiskId;

  const _ErrorCard({
    required this.task,
    required this.cubit,
    required this.fileLabel,
    required this.routeLabel,
    required this.iconEntry,
    this.ossDiskId,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final kind = task.errorKind ?? TransferErrorKind.unknown;
    return Container(
      decoration: _taskCardDecoration(scheme, error: true),
      padding: const EdgeInsets.all(AppDimens.sp3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FileTypeIcon(entry: iconEntry, size: 28),
              const SizedBox(width: AppDimens.sp2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fileLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                      ),
                    ),
                    Text(
                      routeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimens.sp2),
          Text(
            '⚠ ${task.error ?? '传输失败'}',
            style: TextStyle(fontSize: 11, color: scheme.error, height: 1.4),
          ),
          const SizedBox(height: AppDimens.sp2),
          Row(
            children: [
              if (kind == TransferErrorKind.auth && ossDiskId != null)
                _MiniButton(
                  '去修改密钥',
                  onPressed: () async {
                    final rootContext = Navigator.of(
                      context,
                      rootNavigator: true,
                    ).context;
                    Navigator.pop(context);
                    await showAddCloudDiskSheet(
                      rootContext,
                      editDiskId: ossDiskId,
                    );
                  },
                )
              else
                _MiniButton('重试', onPressed: () => cubit.retry(task.id)),
              const SizedBox(width: 4),
              _MiniButton('移除', onPressed: () => cubit.cancel(task.id)),
            ],
          ),
        ],
      ),
    );
  }
}
