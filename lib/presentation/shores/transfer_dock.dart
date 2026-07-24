import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/format.dart';
import '../../data/stats/transfer_stats_store.dart';
import '../../domain/transfer/transfer_task.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';
import '../transfer/transfer_cubit.dart';
import '../transfer/transfer_sheet.dart';

/// 底部传输坞（NEW_UI P2-4 / P2-6 可展开）。
class TransferDock extends StatefulWidget {
  final bool compact;

  const TransferDock({super.key, this.compact = false});

  @override
  State<TransferDock> createState() => _TransferDockState();
}

class _TransferDockState extends State<TransferDock> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final cubit = context.watch<TransferCubit>();
    final active = cubit.activeCount;
    final speed = cubit.aggregateSpeed;
    final stats = cubit.todayStats;
    final samples = cubit.speedHistory;
    final tasks = cubit.state.where((t) => t.isActive).take(3).toList();

    if (!widget.compact) {
      return _desktopDock(
        context,
        active: active,
        speed: speed,
        stats: stats,
        samples: samples,
        cubit: cubit,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_expanded)
          Padding(
            padding: const EdgeInsets.only(bottom: AppDimens.sp2),
            child: GlassPanel(
              radius: AppDimens.radiusCard,
              level: GlassLevel.card,
              padding: const EdgeInsets.all(AppDimens.sp3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          speed > 0 ? formatSpeed(speed) : '—',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        onPressed: () => showTransferSheet(context),
                        child: const Text('全部'),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDimens.sp2),
                  SizedBox(
                    height: 40,
                    child: _Sparkline(samples: samples, thick: true),
                  ),
                  const SizedBox(height: AppDimens.sp2),
                  Text(
                    '今日 ${stats.itemCount} 项 · ${formatSize(stats.byteCount)}',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.mutedInkColor,
                    ),
                  ),
                  if (tasks.isNotEmpty) ...[
                    const SizedBox(height: AppDimens.sp2),
                    for (final t in tasks) _TaskRow(task: t),
                  ],
                ],
              ),
            ),
          ),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: GlassPanel(
              radius: AppDimens.radiusCard,
              level: GlassLevel.card,
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimens.sp4,
                vertical: AppDimens.sp3,
              ),
              child: Row(
                children: [
                  Icon(Icons.waves_rounded, color: context.brandColor),
                  const SizedBox(width: AppDimens.sp3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '传输坞 · $active 项在途',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          speed > 0
                              ? formatSpeed(speed)
                              : '今日 ${stats.itemCount} 项',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.mutedInkColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.expand_more_rounded
                        : Icons.expand_less_rounded,
                    color: context.mutedInkColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _desktopDock(
    BuildContext context, {
    required int active,
    required double speed,
    required TransferDailyStats stats,
    required List<double> samples,
    required TransferCubit cubit,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => showTransferSheet(context),
        child: GlassPanel(
          radius: AppDimens.radiusCard,
          level: GlassLevel.card,
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimens.sp4,
            vertical: AppDimens.sp3,
          ),
          child: Row(
            children: [
              Icon(Icons.waves_rounded, color: context.brandColor),
              const SizedBox(width: AppDimens.sp3),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '传输坞 · $active 项在途',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(
                      '今日已传 ${stats.itemCount} 项 · ${formatSize(stats.byteCount)}',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.mutedInkColor,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 2,
                child: Row(
                  children: [
                    Expanded(child: _Sparkline(samples: samples)),
                    const SizedBox(width: AppDimens.sp2),
                    Text(
                      speed > 0 ? formatSpeed(speed) : '—',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () {
                  if (cubit.hasPaused) {
                    cubit.resumeAll();
                  } else {
                    cubit.pauseAll();
                  }
                },
                child: Text(cubit.hasPaused ? '全部继续' : '全部暂停'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  final TransferTask task;

  const _TaskRow({required this.task});

  @override
  Widget build(BuildContext context) {
    final name = task.items.isNotEmpty
        ? task.items.first.srcPath.split('/').last
        : '传输任务';
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.sp1),
      child: Row(
        children: [
          Expanded(
            child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Text(
            '${(task.progress * 100).toStringAsFixed(0)}%',
            style: TextStyle(fontSize: 11, color: context.mutedInkColor),
          ),
        ],
      ),
    );
  }
}

class _Sparkline extends StatelessWidget {
  final List<double> samples;
  final bool thick;

  const _Sparkline({required this.samples, this.thick = false});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: thick ? 40 : 28,
      child: CustomPaint(
        painter: _SparklinePainter(
          samples: samples,
          color: context.brandColor,
          strokeWidth: thick ? 2.5 : 2,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  final List<double> samples;
  final Color color;
  final double strokeWidth;

  _SparklinePainter({
    required this.samples,
    required this.color,
    this.strokeWidth = 2,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.isEmpty) return;
    final max = samples.reduce((a, b) => a > b ? a : b);
    if (max <= 0) return;
    final paint = Paint()
      ..color = color.withValues(alpha: .85)
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path();
    for (var i = 0; i < samples.length; i++) {
      final x = size.width * i / (samples.length - 1);
      final y = size.height - (samples[i] / max) * size.height;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) =>
      old.samples != samples ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}
