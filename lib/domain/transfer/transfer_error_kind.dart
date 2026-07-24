import 'dart:async';
import 'dart:io';

/// 传输失败分类（NEW_UI P1-4），供 UI 渲染可操作引导。
enum TransferErrorKind { auth, network, conflict, space, unknown }

/// 从异常推断错误种类。不依赖 data 层类型，避免领域层反向依赖 OSS 实现。
TransferErrorKind classifyTransferError(Object error) {
  if (error is StateError) {
    final m = error.message;
    if (m.contains('目标已存在') || m.contains('冲突处理')) {
      return TransferErrorKind.conflict;
    }
  }
  if (error is SocketException || error is TimeoutException) {
    return TransferErrorKind.network;
  }
  // 本地磁盘写满（P1-11）：macOS/Linux ENOSPC=28，Windows=112。
  if (error is FileSystemException) {
    final code = error.osError?.errorCode;
    final text = '${error.message} ${error.osError?.message ?? ''}';
    if (code == 28 || code == 112 || text.contains('No space left')) {
      return TransferErrorKind.space;
    }
  }
  if (error is HttpException) {
    final msg = error.message;
    if (msg.contains('403') || msg.contains('鉴权') || msg.contains('权限')) {
      return TransferErrorKind.auth;
    }
    if (msg.contains('429') ||
        msg.contains('503') ||
        msg.contains('频繁') ||
        msg.contains('网络')) {
      return TransferErrorKind.network;
    }
  }

  // OssException 等在 data 层；用 duck typing 读取 statusCode/code。
  try {
    final dynamic d = error;
    final status = d.statusCode as int?;
    final code = d.code as String?;
    if (status == 403) return TransferErrorKind.auth;
    if (status == 429 || status == 503) return TransferErrorKind.network;
    if (status == 507 || code == 'QuotaExceeded' || code == 'BucketSpaceFull') {
      return TransferErrorKind.space;
    }
  } catch (_) {}

  final text = error.toString();
  if (text.contains('403') ||
      text.contains('鉴权') ||
      text.contains('AccessDenied')) {
    return TransferErrorKind.auth;
  }
  if (text.contains('429') ||
      text.contains('503') ||
      text.contains('频繁') ||
      text.contains('超时') ||
      text.contains('网络')) {
    return TransferErrorKind.network;
  }
  if (text.contains('容量') || text.contains('Quota') || text.contains('空间不足')) {
    return TransferErrorKind.space;
  }
  if (text.contains('目标已存在')) return TransferErrorKind.conflict;
  return TransferErrorKind.unknown;
}
