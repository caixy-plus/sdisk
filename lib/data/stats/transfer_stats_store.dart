import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/atomic_file.dart';

/// 当日传输完成统计（NEW_UI P2-4）。
class TransferDailyStats {
  final String dateKey;
  final int itemCount;
  final int byteCount;

  const TransferDailyStats({
    required this.dateKey,
    this.itemCount = 0,
    this.byteCount = 0,
  });

  static String todayKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }
}

/// 按本地日界持久化传输统计。
class TransferStatsStore {
  File? _file;
  TransferDailyStats _cached = TransferDailyStats(
    dateKey: TransferDailyStats.todayKey(),
  );

  TransferDailyStats get cached => _cached;

  Future<File> _ensureFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    _file = File(p.join(dir.path, 'transfer_stats.json'));
    return _file!;
  }

  Future<TransferDailyStats> load() async {
    final f = await _ensureFile();
    final today = TransferDailyStats.todayKey();
    if (!await f.exists()) {
      _cached = TransferDailyStats(dateKey: today);
      return _cached;
    }
    try {
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final key = m['dateKey'] as String? ?? today;
      if (key != today) {
        _cached = TransferDailyStats(dateKey: today);
        await _persist();
        return _cached;
      }
      _cached = TransferDailyStats(
        dateKey: key,
        itemCount: m['itemCount'] as int? ?? 0,
        byteCount: m['byteCount'] as int? ?? 0,
      );
      return _cached;
    } catch (_) {
      _cached = TransferDailyStats(dateKey: today);
      return _cached;
    }
  }

  Future<void> recordCompletion(int items, int bytes) async {
    await load();
    final today = TransferDailyStats.todayKey();
    if (_cached.dateKey != today) {
      _cached = TransferDailyStats(dateKey: today);
    }
    _cached = TransferDailyStats(
      dateKey: today,
      itemCount: _cached.itemCount + items,
      byteCount: _cached.byteCount + bytes,
    );
    await _persist();
  }

  Future<void> _persist() async {
    final f = await _ensureFile();
    await writeStringAtomically(
      f,
      jsonEncode({
        'dateKey': _cached.dateKey,
        'itemCount': _cached.itemCount,
        'byteCount': _cached.byteCount,
      }),
    );
  }
}
