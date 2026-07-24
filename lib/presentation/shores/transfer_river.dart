import 'package:flutter/material.dart';

import '../file_list/disk_pane.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';

/// 两岸之间的传输河（NEW_UI P2-3 / P2-6 横向）。
class TransferRiver extends StatefulWidget {
  final String leftDiskId;
  final String rightDiskId;
  final String leftPath;
  final String rightPath;
  final int inFlightCount;
  final void Function(DragPayload payload) onDrop;
  final Axis axis;

  const TransferRiver({
    super.key,
    required this.leftDiskId,
    required this.rightDiskId,
    required this.leftPath,
    required this.rightPath,
    required this.inFlightCount,
    required this.onDrop,
    this.axis = Axis.vertical,
  });

  @override
  State<TransferRiver> createState() => _TransferRiverState();
}

class _TransferRiverState extends State<TransferRiver>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flow;

  @override
  void initState() {
    super.initState();
    _flow = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant TransferRiver oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final disable = MediaQuery.of(context).disableAnimations;
    if (widget.inFlightCount > 0 && !disable) {
      if (!_flow.isAnimating) _flow.repeat();
    } else {
      _flow.stop();
    }
  }

  @override
  void dispose() {
    _flow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final horizontal = widget.axis == Axis.horizontal;

    final river = DragTarget<DragPayload>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (d) => widget.onDrop(d.data),
      builder: (context, candidate, rejected) {
        final active = candidate.isNotEmpty;
        return GlassPanel(
          radius: AppDimens.radiusCard,
          level: GlassLevel.surface,
          padding: EdgeInsets.symmetric(
            vertical: horizontal ? AppDimens.sp2 : AppDimens.sp3,
            horizontal: horizontal ? AppDimens.sp3 : 0,
          ),
          child: horizontal
              ? _horizontalBody(context, primary, active)
              : _verticalBody(context, primary, active),
        );
      },
    );

    if (horizontal) {
      return SizedBox(height: 88, child: river);
    }
    return SizedBox(width: 100, child: river);
  }

  Widget _verticalBody(BuildContext context, Color primary, bool active) {
    return Column(
      children: [
        _badge(primary),
        const SizedBox(height: AppDimens.sp2),
        Expanded(
          child: AnimatedBuilder(
            animation: _flow,
            builder: (context, _) => CustomPaint(
              painter: _RiverFlowPainter(
                progress: _flow.value,
                color: primary,
                active: widget.inFlightCount > 0,
                highlight: active,
                horizontal: false,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        if (active) ...[
          Icon(Icons.arrow_downward, color: primary, size: 20),
          Text('松手发送', style: TextStyle(fontSize: 10, color: primary)),
        ] else
          Icon(
            Icons.swap_vert_rounded,
            color: context.mutedInkColor.withValues(alpha: .5),
          ),
      ],
    );
  }

  Widget _horizontalBody(BuildContext context, Color primary, bool active) {
    return Row(
      children: [
        _badge(primary),
        const SizedBox(width: AppDimens.sp2),
        Expanded(
          child: AnimatedBuilder(
            animation: _flow,
            builder: (context, _) => CustomPaint(
              painter: _RiverFlowPainter(
                progress: _flow.value,
                color: primary,
                active: widget.inFlightCount > 0,
                highlight: active,
                horizontal: true,
              ),
              child: const SizedBox(height: 48),
            ),
          ),
        ),
        if (active) ...[
          Icon(Icons.arrow_downward, color: primary, size: 20),
          const SizedBox(width: AppDimens.sp1),
          Text('松手发送', style: TextStyle(fontSize: 10, color: primary)),
        ] else
          Icon(
            Icons.swap_vert_rounded,
            color: context.mutedInkColor.withValues(alpha: .5),
          ),
      ],
    );
  }

  Widget _badge(Color primary) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.sp2,
        vertical: AppDimens.sp1,
      ),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppDimens.sp1),
      ),
      child: Text(
        '传输河 · ${widget.inFlightCount} 在途',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: primary,
        ),
      ),
    );
  }
}

class _RiverFlowPainter extends CustomPainter {
  final double progress;
  final Color color;
  final bool active;
  final bool highlight;
  final bool horizontal;

  _RiverFlowPainter({
    required this.progress,
    required this.color,
    required this.active,
    required this.highlight,
    required this.horizontal,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final border = Paint()
      ..color = highlight ? color : color.withValues(alpha: .25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = highlight ? 2 : 1;
    final rrect = horizontal
        ? RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 4, size.width, size.height - 8),
            const Radius.circular(8),
          )
        : RRect.fromRectAndRadius(
            Rect.fromLTWH(4, 0, size.width - 8, size.height),
            const Radius.circular(8),
          );
    canvas.drawRRect(rrect, border);

    if (!active) return;
    final dot = Paint()..color = color.withValues(alpha: .8);
    for (var i = 0; i < 5; i++) {
      final t = (progress + i * 0.2) % 1.0;
      if (horizontal) {
        final x = size.width * t;
        canvas.drawCircle(Offset(x, size.height / 2), 3, dot);
      } else {
        final y = size.height * t;
        canvas.drawCircle(Offset(size.width / 2, y), 3, dot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RiverFlowPainter old) =>
      old.progress != progress ||
      old.active != active ||
      old.highlight != highlight ||
      old.horizontal != horizontal;
}
