import 'package:flutter/material.dart';

import '../../core/di.dart';
import '../../data/disk/disk_registry.dart';
import '../theme/dimens.dart';
import '../transfer/send_to.dart';
import 'disk_pane.dart';
import 'file_list_cubit.dart';

/// 双栏布局（NEW_UI P1-3）：独立文件栏 + 中缝把手 + 可调分栏。
/// 桌面默认左右；手机 Compact 使用 [axis] = [Axis.vertical] 上下分栏。
///
/// 中缝对齐设计稿 `.split-rail`：8% primary 底 + 橙色虚线双边；
/// 上下分栏显示「↓ 发送到对面 · 松手即传」与「收起 ✕」，左右分栏只留 ⋮⋮ 把手。
class DualPane extends StatefulWidget {
  final String leftDiskId;
  final String rightDiskId;
  final Axis axis;

  /// 上下分栏时中缝「收起 ✕」的回调（退出分栏）。为空则不显示收起入口。
  final VoidCallback? onCollapse;

  const DualPane({
    super.key,
    required this.leftDiskId,
    required this.rightDiskId,
    this.axis = Axis.horizontal,
    this.onCollapse,
  });

  @override
  State<DualPane> createState() => _DualPaneState();
}

class _DualPaneState extends State<DualPane> {
  double _ratio = 0.5;

  /// 两栏 Cubit 由 DualPane 持有并透传给 DiskPane：中缝点击
  /// 「发送到对面」需要读取源栏（左/上）的选中态与对面栏当前目录。
  late final FileListCubit _leftCubit;
  late final FileListCubit _rightCubit;

  static const double _railExtent = 28.0;

  @override
  void initState() {
    super.initState();
    final registry = getIt<DiskRegistry>();
    _leftCubit = FileListCubit(registry, widget.leftDiskId);
    _rightCubit = FileListCubit(registry, widget.rightDiskId);
  }

  @override
  void didUpdateWidget(covariant DualPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    // DiskPane 的 key 随 diskId 变化会整体换新 State，didUpdateWidget 不会
    // 触发，因此换盘切换由这里驱动。
    if (oldWidget.leftDiskId != widget.leftDiskId) {
      _leftCubit.switchDisk(widget.leftDiskId);
    }
    if (oldWidget.rightDiskId != widget.rightDiskId) {
      _rightCubit.switchDisk(widget.rightDiskId);
    }
  }

  @override
  void dispose() {
    _leftCubit.close();
    _rightCubit.close();
    super.dispose();
  }

  /// 中缝点击 = 与拖拽落点相同的入口：源栏选中项发送到对面栏当前目录。
  /// 源栏无选中（或选中已失效）时为空操作，对齐设计稿行为。
  void _sendSelectionToPeer() {
    final selected = _leftCubit.state.selected;
    if (selected.isEmpty) return;
    final entries = _leftCubit.state.entries
        .where((e) => selected.contains(e.path))
        .toList();
    if (entries.isEmpty) return;
    showSendToDialog(
      context,
      srcDiskId: widget.leftDiskId,
      entries: entries,
      dstBaseDir: _rightCubit.state.path,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        if (widget.axis == Axis.vertical) {
          return _buildVertical(c);
        }
        return _buildHorizontal(c);
      },
    );
  }

  Widget _buildHorizontal(BoxConstraints c) {
    final w = c.maxWidth;
    final leftW = (w - _railExtent) * _ratio;
    final rightW = (w - _railExtent) * (1 - _ratio);
    return Row(
      children: [
        SizedBox(
          width: leftW,
          child: _pane(
            diskId: widget.leftDiskId,
            cubit: _leftCubit,
            keySuffix: 'left',
            tag: '浏览',
          ),
        ),
        _rail(
          vertical: false,
          onDrag: (d) {
            setState(() {
              _ratio = (_ratio + d.delta.dx / (w - _railExtent)).clamp(
                0.3,
                0.7,
              );
            });
          },
        ),
        SizedBox(
          width: rightW,
          child: _pane(
            diskId: widget.rightDiskId,
            cubit: _rightCubit,
            keySuffix: 'right',
            tag: '目标',
          ),
        ),
      ],
    );
  }

  Widget _buildVertical(BoxConstraints c) {
    final h = c.maxHeight;
    final topH = (h - _railExtent) * _ratio;
    final bottomH = (h - _railExtent) * (1 - _ratio);
    return Column(
      children: [
        SizedBox(
          height: topH,
          child: _pane(
            diskId: widget.leftDiskId,
            cubit: _leftCubit,
            keySuffix: 'top',
            tag: '浏览',
          ),
        ),
        _rail(
          vertical: true,
          onDrag: (d) {
            setState(() {
              _ratio = (_ratio + d.delta.dy / (h - _railExtent)).clamp(
                0.3,
                0.7,
              );
            });
          },
        ),
        SizedBox(
          height: bottomH,
          child: _pane(
            diskId: widget.rightDiskId,
            cubit: _rightCubit,
            keySuffix: 'bottom',
            tag: '目标',
          ),
        ),
      ],
    );
  }

  Widget _pane({
    required String diskId,
    required FileListCubit cubit,
    required String keySuffix,
    required String tag,
  }) {
    return DiskPane(
      key: ValueKey('$keySuffix-$diskId'),
      diskId: diskId,
      cubit: cubit,
      tag: tag,
      dense: widget.axis == Axis.vertical,
    );
  }

  /// 设计稿 `.split-rail`：8% primary 底 + 虚线双边，整体可点击发送，
  /// 同时保留拖动调比例。
  Widget _rail({
    required bool vertical,
    required ValueChanged<DragUpdateDetails> onDrag,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    return MouseRegion(
      cursor: vertical
          ? SystemMouseCursors.resizeUpDown
          : SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _sendSelectionToPeer,
        onVerticalDragUpdate: vertical ? onDrag : null,
        onHorizontalDragUpdate: vertical ? null : onDrag,
        child: Container(
          width: vertical ? double.infinity : _railExtent,
          height: vertical ? _railExtent : double.infinity,
          color: primary.withValues(alpha: 0.08),
          child: CustomPaint(
            painter: _DashedRailPainter(
              vertical: vertical,
              color: primary.withValues(alpha: 0.35),
            ),
            child: vertical
                ? _verticalRailContent(primary)
                : Center(child: _grip(primary)),
          ),
        ),
      ),
    );
  }

  /// 上下分栏：文案「↓ 发送到对面 · 松手即传」+ 尾部「收起 ✕」。
  Widget _verticalRailContent(Color primary) {
    return Stack(
      alignment: Alignment.center,
      children: [
        Center(
          child: Text(
            '↓ 发送到对面 · 松手即传',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: primary,
              height: 1,
            ),
          ),
        ),
        if (widget.onCollapse != null)
          Positioned(
            right: AppDimens.sp2,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onCollapse,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimens.sp2,
                  vertical: AppDimens.sp1,
                ),
                child: Text(
                  '收起 ✕',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: primary.withValues(alpha: 0.85),
                    height: 1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 左右分栏：仅竖排 ⋮⋮ 把手（设计稿 `.split-rail .grip`）。
  Widget _grip(Color primary) {
    return Text(
      '⋮⋮',
      style: TextStyle(
        fontSize: 12,
        height: 1,
        color: primary.withValues(alpha: 0.85),
        letterSpacing: 2,
      ),
    );
  }
}

/// 中缝两边的橙色虚线：上下分栏画在上/下边，左右分栏画在左/右边。
class _DashedRailPainter extends CustomPainter {
  /// true = 上下分栏的横向中缝。
  final bool vertical;
  final Color color;

  const _DashedRailPainter({required this.vertical, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    if (vertical) {
      _dashedLine(canvas, paint, Offset(0, 0.5), Offset(size.width, 0.5));
      _dashedLine(
        canvas,
        paint,
        Offset(0, size.height - 0.5),
        Offset(size.width, size.height - 0.5),
      );
    } else {
      _dashedLine(canvas, paint, Offset(0.5, 0), Offset(0.5, size.height));
      _dashedLine(
        canvas,
        paint,
        Offset(size.width - 0.5, 0),
        Offset(size.width - 0.5, size.height),
      );
    }
  }

  void _dashedLine(Canvas canvas, Paint paint, Offset a, Offset b) {
    const dash = 4.0;
    const gap = 3.0;
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    var dist = 0.0;
    while (dist < total) {
      final end = (dist + dash).clamp(0.0, total);
      canvas.drawLine(a + dir * dist, a + dir * end, paint);
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRailPainter old) =>
      old.color != color || old.vertical != vertical;
}
