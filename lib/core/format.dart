import 'package:intl/intl.dart';

/// 文件大小格式化。单位口径：1 KiB = 1024 B（DESIGN §13.4）。
String formatSize(int? bytes) {
  if (bytes == null) return '—';
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  double size = bytes / 1024;
  int i = 0;
  while (size >= 1024 && i < units.length - 1) {
    size /= 1024;
    i++;
  }
  return '${size.toStringAsFixed(size >= 10 ? 0 : 1)} ${units[i]}';
}

/// 修改时间：UTC → 本地时区显示（DESIGN §13.4）。
String formatTime(DateTime? utc) {
  if (utc == null) return '';
  final local = utc.toLocal();
  return DateFormat('yyyy-MM-dd HH:mm').format(local);
}

/// 速度格式化。
String formatSpeed(double bytesPerSec) {
  if (bytesPerSec <= 0) return '';
  return '${formatSize(bytesPerSec.round())}/s';
}

/// 剩余时间格式化。
String formatEta(int? sec) {
  if (sec == null || sec <= 0) return '';
  if (sec < 60) return '$sec 秒';
  if (sec < 3600) return '${(sec / 60).round()} 分';
  return '${(sec / 3600).toStringAsFixed(1)} 时';
}

/// 相对时间（NEW_UI P0-4）：今天显示时刻，昨天显示「昨天 HH:mm」，
/// 7 天内「N 天前」，其后显示日期。
String formatRelativeTime(DateTime? utc) {
  if (utc == null) return '';
  final local = utc.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final diff = today.difference(day).inDays;

  if (diff == 0) {
    return DateFormat('HH:mm').format(local);
  }
  if (diff == 1) {
    return '昨天 ${DateFormat('HH:mm').format(local)}';
  }
  if (diff < 7) {
    return '$diff 天前';
  }
  if (diff < 14) {
    return '上周';
  }
  if (local.year == now.year) {
    return DateFormat('M月d日').format(local);
  }
  return DateFormat('yyyy-M-d').format(local);
}
