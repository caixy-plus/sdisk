import 'package:equatable/equatable.dart';

import 'transfer_error_kind.dart';

/// 传输模式（DESIGN §6.3）。默认复制；移动需"先校验后删源"事务语义。
enum TransferMode { copy, move }

/// 同名冲突策略（DESIGN §6.4）。
enum ConflictPolicy { overwrite, skip, keepBoth, ask }

enum TransferState {
  queued,
  running,
  paused,
  completed,
  failed,
  canceled,
  partial,
}

/// 单个文件的传输项，是续传锚点（DESIGN §9）。
/// 多文件任务可精确恢复到中断的那一个文件及其偏移。
class TransferItem extends Equatable {
  final String srcPath;
  final String dstPath;
  final int size;
  final bool isDirectory;
  final TransferState state;
  final int offset;

  // 续传上下文（按盘类型选填）
  final String? etag;
  final String? ossUploadId;
  final List<int>? completedParts;
  final int? lastAckedChunk;

  const TransferItem({
    required this.srcPath,
    required this.dstPath,
    required this.size,
    this.isDirectory = false,
    this.state = TransferState.queued,
    this.offset = 0,
    this.etag,
    this.ossUploadId,
    this.completedParts,
    this.lastAckedChunk,
  });

  TransferItem copyWith({TransferState? state, int? offset}) => TransferItem(
    srcPath: srcPath,
    dstPath: dstPath,
    size: size,
    isDirectory: isDirectory,
    state: state ?? this.state,
    offset: offset ?? this.offset,
    etag: etag,
    ossUploadId: ossUploadId,
    completedParts: completedParts,
    lastAckedChunk: lastAckedChunk,
  );

  @override
  List<Object?> get props => [
    srcPath,
    dstPath,
    size,
    isDirectory,
    state,
    offset,
  ];
}

/// 传输任务（DESIGN §9）。
class TransferTask extends Equatable {
  final String id;
  final String srcDiskId;
  final String dstDiskId;
  final TransferMode mode;
  final ConflictPolicy conflictPolicy;
  final List<TransferItem> items;
  final int totalBytes;
  final int transferredBytes;
  final TransferState state;
  final double speed; // bytes/s
  final int? etaSec;
  final int priority;
  final int retryCount;
  final String? error;
  final TransferErrorKind? errorKind;
  final DateTime createdAt;

  const TransferTask({
    required this.id,
    required this.srcDiskId,
    required this.dstDiskId,
    required this.mode,
    required this.items,
    required this.totalBytes,
    required this.createdAt,
    this.conflictPolicy = ConflictPolicy.ask,
    this.transferredBytes = 0,
    this.state = TransferState.queued,
    this.speed = 0,
    this.etaSec,
    this.priority = 0,
    this.retryCount = 0,
    this.error,
    this.errorKind,
  });

  double get progress => totalBytes == 0 ? 0 : transferredBytes / totalBytes;

  bool get isActive =>
      state == TransferState.queued ||
      state == TransferState.running ||
      state == TransferState.paused;

  TransferTask copyWith({
    List<TransferItem>? items,
    int? transferredBytes,
    TransferState? state,
    double? speed,
    int? etaSec,
    int? retryCount,
    String? error,
    TransferErrorKind? errorKind,
    bool clearError = false,
  }) {
    return TransferTask(
      id: id,
      srcDiskId: srcDiskId,
      dstDiskId: dstDiskId,
      mode: mode,
      conflictPolicy: conflictPolicy,
      items: items ?? this.items,
      totalBytes: totalBytes,
      transferredBytes: transferredBytes ?? this.transferredBytes,
      state: state ?? this.state,
      speed: speed ?? this.speed,
      etaSec: etaSec ?? this.etaSec,
      priority: priority,
      retryCount: retryCount ?? this.retryCount,
      error: clearError ? null : (error ?? this.error),
      errorKind: clearError ? null : (errorKind ?? this.errorKind),
      createdAt: createdAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    state,
    transferredBytes,
    speed,
    items,
    error,
    errorKind,
  ];
}
