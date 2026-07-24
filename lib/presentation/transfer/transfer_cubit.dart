import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/stats/transfer_stats_store.dart';
import '../../domain/transfer/transfer_manager.dart';
import '../../domain/transfer/transfer_task.dart';

/// 投影 TransferManager 的任务列表 + 速度采样 / 今日统计（NEW_UI P2-4）。
class TransferCubit extends Cubit<List<TransferTask>> {
  final TransferManager _manager;
  final TransferStatsStore _stats;
  late final StreamSubscription<List<TransferTask>> _sub;
  Timer? _speedTimer;
  final List<double> _speedSamples = List<double>.filled(60, 0);
  int _speedHead = 0;
  final Set<String> _recordedCompleted = {};
  TransferDailyStats _todayStats = TransferDailyStats(
    dateKey: TransferDailyStats.todayKey(),
  );

  TransferCubit(this._manager, this._stats) : super(_manager.tasks) {
    _sub = _manager.stream.listen(_onTasks);
    _stats.load().then((s) {
      _todayStats = s;
      _tickUi();
    });
    _speedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _pushSpeedSample();
      _tickUi();
    });
  }

  int get activeCount => state.where((t) => t.isActive).length;

  double get aggregateSpeed => state
      .where((t) => t.state == TransferState.running)
      .fold<double>(0, (sum, t) => sum + t.speed);

  List<double> get speedHistory {
    final out = <double>[];
    for (var i = 0; i < 60; i++) {
      out.add(_speedSamples[(_speedHead + i) % 60]);
    }
    return out;
  }

  TransferDailyStats get todayStats => _todayStats;

  void _onTasks(List<TransferTask> tasks) {
    for (final t in tasks) {
      if (t.state == TransferState.completed &&
          !_recordedCompleted.contains(t.id)) {
        _recordedCompleted.add(t.id);
        final items = t.items.length;
        final bytes = t.totalBytes;
        _stats.recordCompletion(items, bytes).then((_) async {
          _todayStats = await _stats.load();
          _tickUi();
        });
      }
    }
    emit(tasks);
    _pushSpeedSample();
  }

  void _pushSpeedSample() {
    _speedSamples[_speedHead] = aggregateSpeed;
    _speedHead = (_speedHead + 1) % 60;
  }

  void _tickUi() {
    if (!isClosed) emit([...state]);
  }

  void pause(String id) => _manager.pause(id);
  void resume(String id) => _manager.resume(id);
  void cancel(String id) => _manager.cancel(id);
  void retry(String id) => _manager.retry(id);
  void clearFinished() => _manager.clearFinished();

  void pauseAll() {
    for (final t in state.where((t) => t.state == TransferState.running)) {
      _manager.pause(t.id);
    }
  }

  void resumeAll() {
    for (final t in state.where((t) => t.state == TransferState.paused)) {
      _manager.resume(t.id);
    }
  }

  bool get hasPaused => state.any((t) => t.state == TransferState.paused);

  @override
  Future<void> close() {
    _speedTimer?.cancel();
    _sub.cancel();
    return super.close();
  }
}
