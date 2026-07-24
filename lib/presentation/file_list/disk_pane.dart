import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/di.dart';
import '../../core/format.dart';
import '../../data/disk/disk_registry.dart';
import '../../domain/disk/disk.dart';
import '../../domain/disk/file_entry.dart';
import '../../domain/transfer/transfer_task.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';
import '../transfer/send_to.dart';
import '../widgets/disk_avatar.dart';
import '../widgets/file_placeholders.dart';
import '../widgets/file_type_icon.dart';
import 'file_list_cubit.dart';

/// 分栏拖拽载荷：源盘 + 被拖条目（支持目录和多选）。
class DragPayload {
  final String srcDiskId;
  final List<FileEntry> entries;
  DragPayload(this.srcDiskId, this.entries);
}

/// 单个独立文件栏（NEW_UI P1-3 / P2-2 受控两岸模式）。
/// 栏头 / 栏底 / 落点 / 文件行对齐设计稿 pane-head / pane-foot / peer-drop / file-row。
class DiskPane extends StatefulWidget {
  final String diskId;
  final FileListCubit? cubit;
  final bool showDiskSelector;
  final String? shoreHeader;
  final bool showOssHint;
  final List<TransferTask> ghostTasks;

  /// 设计稿 `.pane-tag`：栏头橙色角色标签（如「浏览」/「目标」），空则不显示。
  final String? tag;

  /// 上下分栏等高度紧张场景：栏头收敛为单行（隐藏类型 / 路径副标题）。
  final bool dense;

  const DiskPane({
    super.key,
    required this.diskId,
    this.cubit,
    this.showDiskSelector = true,
    this.shoreHeader,
    this.showOssHint = true,
    this.ghostTasks = const [],
    this.tag,
    this.dense = false,
  });

  /// 双栏经典模式兼容构造。
  factory DiskPane.legacy({Key? key, required String initialDiskId}) =>
      DiskPane(key: key, diskId: initialDiskId);

  @override
  State<DiskPane> createState() => _DiskPaneState();
}

class _DiskPaneState extends State<DiskPane> {
  final DiskRegistry _registry = getIt<DiskRegistry>();
  FileListCubit? _ownedCubit;

  FileListCubit get _cubit => widget.cubit ?? _ownedCubit!;

  String get _diskId => widget.diskId;

  Disk get _disk {
    try {
      return _registry.disks.firstWhere((d) => d.id == _diskId);
    } catch (_) {
      return _registry.disks.first;
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.cubit == null) {
      _ownedCubit = FileListCubit(_registry, widget.diskId);
    }
  }

  @override
  void didUpdateWidget(covariant DiskPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.diskId != widget.diskId) {
      _cubit.switchDisk(widget.diskId);
    }
  }

  @override
  void dispose() {
    _ownedCubit?.close();
    super.dispose();
  }

  void _onDrop(DragPayload payload, {String? dstDir}) {
    final target = dstDir ?? _cubit.state.path;
    if (payload.srcDiskId == _diskId &&
        payload.entries.any(
          (entry) =>
              entry.path == target || target.startsWith('${entry.path}/'),
        )) {
      return;
    }
    showSendToDialog(
      context,
      srcDiskId: payload.srcDiskId,
      entries: payload.entries,
      dstBaseDir: target,
    );
  }

  String _typeLabel(DiskType type) {
    switch (type) {
      case DiskType.oss:
        return '阿里云 OSS';
      case DiskType.local:
        return '本机';
      case DiskType.lan:
        return '局域网';
      case DiskType.bluetooth:
        return '蓝牙';
    }
  }

  String _pathLabel(String path) => path == '/' ? '/' : path;

  int _payloadBytes(List<FileEntry> entries) => entries
      .where((e) => !e.isDir)
      .fold<int>(0, (sum, e) => sum + (e.size ?? 0));

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _cubit,
      child: GlassPanel(
        radius: AppDimens.radiusCard,
        level: GlassLevel.card,
        padding: const EdgeInsets.all(AppDimens.sp2),
        child: Column(
          children: [
            if (widget.shoreHeader != null) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.shoreHeader!,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: context.brandColor,
                  ),
                ),
              ),
              const SizedBox(height: AppDimens.sp2),
            ] else if (widget.showDiskSelector) ...[
              BlocBuilder<FileListCubit, FileListState>(
                builder: (context, state) => _paneHead(state),
              ),
              SizedBox(height: widget.dense ? AppDimens.sp1 : AppDimens.sp2),
            ],
            Expanded(
              child: BlocBuilder<FileListCubit, FileListState>(
                builder: (context, state) => _list(context, state),
              ),
            ),
            if (widget.showOssHint &&
                (_disk.type == DiskType.oss ||
                    _disk.type == DiskType.bluetooth)) ...[
              const SizedBox(height: AppDimens.sp1),
              _paneFoot(context),
            ],
          ],
        ),
      ),
    );
  }

  /// 设计稿 `.pane-foot`：顶部虚线分隔的 10.5px muted 脚注行。
  Widget _paneFoot(BuildContext context) {
    final isOss = _disk.type == DiskType.oss;
    final label = isOss ? 'OSS 下行计费 · 复制默认，不删源' : '蓝牙通道 · 建议单批 <50MB';
    final color = isOss ? AppColors.ossBlue : AppColors.btPurple;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 1,
          width: double.infinity,
          child: CustomPaint(
            painter: _DashedLinePainter(
              color: context.inkColor.withValues(alpha: 0.12),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 12, color: color),
              const SizedBox(width: AppDimens.sp1),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: context.mutedInkColor,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 设计稿 `.pane-head`：pane-tag + 盘选择器 + 右侧条目计数 + 排序 / 上一级。
  Widget _paneHead(FileListState state) {
    final disk = _disk;
    final dense = widget.dense;
    final count = state.status == FileListStatus.ready
        ? state.visible.length
        : null;
    return Row(
      children: [
        if (widget.tag != null) ...[
          _PaneTag(label: widget.tag!),
          const SizedBox(width: AppDimens.sp2),
        ],
        Expanded(
          child: PopupMenuButton<String>(
            tooltip: '切换盘',
            offset: Offset(0, dense ? 30 : 38),
            onSelected: (id) => _cubit.switchDisk(id),
            itemBuilder: (_) => [
              for (final d in _registry.disks)
                PopupMenuItem(
                  value: d.id,
                  child: Row(
                    children: [
                      DiskAvatar(type: d.type, size: 24),
                      const SizedBox(width: AppDimens.sp2),
                      Expanded(child: Text(d.nickname)),
                    ],
                  ),
                ),
            ],
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppDimens.sp1,
                vertical: dense ? 2 : AppDimens.sp1,
              ),
              child: Row(
                children: [
                  DiskAvatar(type: disk.type, size: dense ? 22 : 28),
                  const SizedBox(width: AppDimens.sp2),
                  Expanded(
                    child: dense
                        ? Text(
                            disk.nickname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12.5,
                              height: 1.2,
                            ),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                disk.nickname,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                  height: 1.2,
                                ),
                              ),
                              Text(
                                '${_typeLabel(disk.type)} · ${_pathLabel(state.path)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: context.mutedInkColor,
                                  height: 1.2,
                                ),
                              ),
                            ],
                          ),
                  ),
                  Icon(
                    Icons.expand_more,
                    size: 18,
                    color: context.mutedInkColor,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (count != null)
          Padding(
            padding: const EdgeInsets.only(right: AppDimens.sp1),
            child: Text(
              '$count 项',
              style: TextStyle(fontSize: 10.5, color: context.mutedInkColor),
            ),
          ),
        IconButton(
          icon: const Icon(Icons.sort, size: 18),
          tooltip: '排序',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          padding: EdgeInsets.zero,
          onPressed: () => _showSortMenu(context, state),
        ),
        IconButton(
          icon: const Icon(Icons.arrow_upward, size: 18),
          tooltip: '上一级',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
          padding: EdgeInsets.zero,
          onPressed: state.path == '/' ? null : _cubit.goUp,
        ),
      ],
    );
  }

  void _showSortMenu(BuildContext context, FileListState state) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppDimens.sp3),
          child: GlassPanel(
            radius: AppDimens.radiusSheet,
            level: GlassLevel.overlay,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final s in FileSort.values)
                  ListTile(
                    title: Text(_sortLabel(s)),
                    trailing: state.sort == s
                        ? Icon(
                            state.ascending
                                ? Icons.arrow_downward
                                : Icons.arrow_upward,
                            size: 16,
                          )
                        : null,
                    onTap: () {
                      _cubit.setSort(s);
                      Navigator.pop(ctx);
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _sortLabel(FileSort s) {
    switch (s) {
      case FileSort.name:
        return '按名称';
      case FileSort.size:
        return '按大小';
      case FileSort.mtime:
        return '按时间';
      case FileSort.type:
        return '按类型';
    }
  }

  Widget _list(BuildContext context, FileListState state) {
    if (!_disk.online) {
      return DiskOfflineView(
        disk: _disk,
        onReconnect: () async {
          await _registry.probe(_diskId);
          if (mounted) _cubit.refresh();
        },
      );
    }
    if (state.status == FileListStatus.loading ||
        state.status == FileListStatus.initial) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.status == FileListStatus.error) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline),
            const SizedBox(height: AppDimens.sp2),
            Text(state.error ?? '出错', textAlign: TextAlign.center),
            TextButton(onPressed: _cubit.refresh, child: const Text('重试')),
          ],
        ),
      );
    }
    final items = state.visible;
    return DragTarget<DragPayload>(
      onWillAcceptWithDetails: (d) =>
          d.data.srcDiskId != _diskId ||
          d.data.entries.every((entry) => entry.path != state.path),
      onAcceptWithDetails: (d) => _onDrop(d.data),
      builder: (context, candidate, rejected) {
        final highlight = candidate.isNotEmpty;
        return _DropZone(
          active: highlight,
          label: '松手复制到此',
          child: items.isEmpty && widget.ghostTasks.isEmpty
              ? FolderEmptyView(
                  kind: widget.shoreHeader?.contains('左岸') == true
                      ? FolderEmptyKind.shoreSource
                      : widget.shoreHeader?.contains('右岸') == true
                      ? FolderEmptyKind.shoreTarget
                      : FolderEmptyKind.dropZone,
                )
              : ListView.separated(
                  itemCount: widget.ghostTasks.length + items.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 2),
                  itemBuilder: (_, i) {
                    if (i < widget.ghostTasks.length) {
                      return _ghostRow(widget.ghostTasks[i]);
                    }
                    return _tile(items[i - widget.ghostTasks.length]);
                  },
                ),
        );
      },
    );
  }

  /// 设计稿 `.file-row.ghost`：橙色虚线边框行 + 虚线勾选圈 +「正在写入 · N%」。
  Widget _ghostRow(TransferTask task) {
    final scheme = Theme.of(context).colorScheme;
    final primary = scheme.primary;
    final item = task.items.isEmpty ? null : task.items.first;
    final name = item == null ? '写入中' : item.dstPath.split('/').last;
    final entry = FileEntry(
      diskId: task.dstDiskId,
      path: item?.dstPath ?? '/',
      name: name,
      isDir: item?.isDirectory ?? false,
    );
    return CustomPaint(
      painter: _DashedBorderPainter(
        color: primary.withValues(alpha: 0.55),
        fillColor: primary.withValues(alpha: 0.10),
        strokeWidth: 1,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimens.sp2,
          vertical: 5,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 16,
              height: 16,
              child: CustomPaint(
                painter: _DashedCirclePainter(
                  color: primary.withValues(alpha: 0.55),
                ),
              ),
            ),
            const SizedBox(width: AppDimens.sp2),
            FileTypeIcon(entry: entry, size: 28),
            const SizedBox(width: AppDimens.sp2),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      height: 1.2,
                    ),
                  ),
                  Text(
                    '正在写入 · ${(task.progress * 100).toStringAsFixed(0)}%',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      color: scheme.onSurfaceVariant,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 设计稿 `.file-row`：透明底 40px 紧凑行，选中橙边橙底，圆角 radiusRow。
  Widget _tile(FileEntry e) {
    final scheme = Theme.of(context).colorScheme;
    final primary = scheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selected = _cubit.state.selected.contains(e.path);
    final row = Material(
      color: selected
          ? primary.withValues(alpha: isDark ? 0.14 : 0.10)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(AppDimens.radiusRow),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppDimens.radiusRow),
        onTap: () => _cubit.state.isMultiSelect
            ? _cubit.toggleSelect(e.path)
            : _cubit.open(e),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimens.sp2,
            vertical: 5,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppDimens.radiusRow),
            border: Border.all(
              color: selected
                  ? primary.withValues(alpha: 0.55)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            children: [
              FileTypeIcon(entry: e, size: 28),
              const SizedBox(width: AppDimens.sp2),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        height: 1.2,
                      ),
                    ),
                    Text(
                      e.isDir
                          ? formatRelativeTime(e.mtimeUtc)
                          : '${formatSize(e.size)} · ${formatRelativeTime(e.mtimeUtc)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final draggableChild = e.isDir
        ? DragTarget<DragPayload>(
            onWillAcceptWithDetails: (d) => d.data.entries.every(
              (entry) =>
                  entry.path != e.path &&
                  (d.data.srcDiskId != _diskId ||
                      !e.path.startsWith('${entry.path}/')),
            ),
            onAcceptWithDetails: (d) => _onDrop(d.data, dstDir: e.path),
            builder: (context, candidate, rejected) => _DropZone(
              active: candidate.isNotEmpty,
              label: '松手复制到此',
              child: row,
            ),
          )
        : row;

    final selectedEntries = _cubit.state.entries
        .where((entry) => _cubit.state.selected.contains(entry.path))
        .toList();
    final dragEntries = selected && selectedEntries.isNotEmpty
        ? selectedEntries
        : [e];
    final dragBytes = _payloadBytes(dragEntries);

    return Draggable<DragPayload>(
      data: DragPayload(_diskId, dragEntries),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: _dragFeedback(e, dragEntries.length, dragBytes),
      childWhenDragging: Opacity(
        opacity: 0.45,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            draggableChild,
            Padding(
              padding: const EdgeInsets.only(
                top: AppDimens.sp1,
                left: AppDimens.sp4,
              ),
              child: Text(
                '拖拽中',
                style: TextStyle(fontSize: 10, color: scheme.primary),
              ),
            ),
          ],
        ),
      ),
      child: GestureDetector(
        onLongPress: () => _cubit.toggleSelect(e.path),
        child: draggableChild,
      ),
    );
  }

  Widget _dragFeedback(FileEntry e, int count, int bytes) {
    return Material(
      color: Colors.transparent,
      elevation: 8,
      child: GlassPanel(
        radius: AppDimens.radiusSmall,
        level: GlassLevel.overlay,
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimens.sp3,
          vertical: AppDimens.sp2,
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FileTypeIcon(entry: e, size: 28),
                    const SizedBox(width: AppDimens.sp2),
                    Text(
                      count > 1 ? '${e.name} 等 $count 项' : e.name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimens.sp1),
                Text(
                  '复制 · ${formatSize(bytes > 0 ? bytes : e.size)}',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            if (count > 1)
              Positioned(
                right: -8,
                top: -8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(fontSize: 10, color: Colors.white),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 设计稿 `.pane-tag`：10px 橙色角色标签。
class _PaneTag extends StatelessWidget {
  final String label;

  const _PaneTag({required this.label});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: primary,
          height: 1.2,
        ),
      ),
    );
  }
}

/// 设计稿 `.peer-drop.hot`：橙色虚线落点高亮 + 居中悬浮实心提示胶囊。
class _DropZone extends StatelessWidget {
  final bool active;
  final String label;
  final Widget child;

  const _DropZone({
    required this.active,
    required this.label,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!active) return child;
    final primary = Theme.of(context).colorScheme.primary;
    return Stack(
      children: [
        Padding(padding: const EdgeInsets.all(2), child: child),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: _DashedBorderPainter(
                color: primary.withValues(alpha: 0.55),
                fillColor: primary.withValues(alpha: 0.07),
                strokeWidth: 1.5,
              ),
            ),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimens.sp3,
                  vertical: AppDimens.sp1,
                ),
                decoration: BoxDecoration(
                  color: primary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    height: 1.2,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 圆角矩形虚线描边（可选底色填充）：落点高亮与 ghost 写入行共用。
class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final Color? fillColor;
  final double strokeWidth;

  _DashedBorderPainter({
    required this.color,
    this.fillColor,
    this.strokeWidth = 2,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(AppDimens.radiusRow),
    );
    if (fillColor != null) {
      canvas.drawRRect(r, Paint()..color = fillColor!);
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    const dash = 6.0;
    const gap = 4.0;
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
  bool shouldRepaint(covariant _DashedBorderPainter old) =>
      old.color != color ||
      old.fillColor != fillColor ||
      old.strokeWidth != strokeWidth;
}

/// 水平虚线（pane-foot 顶部分隔线）。
class _DashedLinePainter extends CustomPainter {
  final Color color;

  _DashedLinePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    const dash = 4.0;
    const gap = 3.0;
    var dist = 0.0;
    while (dist < size.width) {
      final next = (dist + dash).clamp(0.0, size.width);
      canvas.drawLine(Offset(dist, 0.5), Offset(next, 0.5), paint);
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter old) => old.color != color;
}

/// 虚线圆（ghost 行的勾选圈）。
class _DashedCirclePainter extends CustomPainter {
  final Color color;

  _DashedCirclePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final radius = (size.shortestSide - 1.5) / 2;
    final center = size.center(Offset.zero);
    const segments = 8;
    const step = 2 * math.pi / segments;
    const sweep = step * 0.55;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < segments; i++) {
      canvas.drawArc(rect, i * step, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter old) => old.color != color;
}
