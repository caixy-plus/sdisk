import 'dart:async';

import '../../data/disk/disk_registry.dart';
import '../disk/disk_repository.dart';
import '../disk/file_entry.dart';
import 'transfer_error_kind.dart';
import 'transfer_task.dart';

/// 传输引擎核心（DESIGN §7/§8.2，Data/Domain 层）。
///
/// 当前里程碑实现：流式管道传输（源 read Stream → 目标 write Stream），
/// 适用任意两盘；复制/移动事务语义（先校验后删源）；全局并发控制；
/// 进度流推送。续传/中转/重试退避在后续里程碑补全。
class TransferManager {
  final DiskRepository? Function(String diskId) _repoFor;

  TransferManager(DiskRegistry registry) : _repoFor = registry.repoFor;

  /// 可注入仓库解析器，供纯逻辑测试和独立运行环境使用。
  TransferManager.withRepoResolver(this._repoFor);

  final List<TransferTask> _tasks = [];
  final _controller = StreamController<List<TransferTask>>.broadcast();

  static const int _maxConcurrent = 3;
  int _running = 0;
  final Set<String> _activeTaskIds = {};
  final Set<String> _resumePending = {};

  /// 目标目录锁键（R1，DESIGN §7.3）：(dstDiskId, 公共目标目录)。
  /// 键被占用的 queued 任务暂不调度，封堵 keepBoth「查重→定名→写入」
  /// 的 TOCTOU（两任务可同时定名同一路径互相覆盖）；不同键不受影响。
  /// 生命周期与 [_activeTaskIds] 一致：调度时登记，任务结束释放。
  final Set<String> _targetLockKeys = {};

  /// 任务列表变更流，供 TransferCubit 投影（DESIGN §8.2）。
  Stream<List<TransferTask>> get stream => _controller.stream;

  List<TransferTask> get tasks => List.unmodifiable(_tasks);

  void _emit() => _controller.add(tasks);

  /// 入队一个传输任务并尝试调度。
  void enqueue(TransferTask task) {
    _tasks.insert(0, task);
    _emit();
    _pump();
  }

  void _pump() {
    if (_running >= _maxConcurrent) return;
    final next = _tasks.lastWhere(
      (t) =>
          t.state == TransferState.queued &&
          !_activeTaskIds.contains(t.id) &&
          !_targetLockKeys.contains(_targetLockKey(t)),
      orElse: () => _none,
    );
    if (identical(next, _none)) return;
    final lockKey = _targetLockKey(next);
    _running++;
    _activeTaskIds.add(next.id);
    _targetLockKeys.add(lockKey);
    _run(next).whenComplete(() {
      _running--;
      _activeTaskIds.remove(next.id);
      _targetLockKeys.remove(lockKey);
      if (_resumePending.remove(next.id)) {
        _queuePausedTask(next.id);
      }
      _pump();
    });
    _pump(); // 继续填满并发额度
  }

  /// 任务的目标锁键：目标盘 + 所有项目标路径的公共父目录。
  /// 多选发送共享同一基目录；单文件任务即其父目录。
  static String _targetLockKey(TransferTask task) {
    var common = const <String>[];
    var first = true;
    for (final item in task.items) {
      final slash = item.dstPath.lastIndexOf('/');
      final parent = slash <= 0 ? '/' : item.dstPath.substring(0, slash);
      final segs = parent.split('/').where((s) => s.isNotEmpty).toList();
      if (first) {
        common = segs;
        first = false;
      } else {
        var i = 0;
        while (i < common.length && i < segs.length && common[i] == segs[i]) {
          i++;
        }
        common = common.sublist(0, i);
      }
    }
    final dir = common.isEmpty ? '/' : '/${common.join('/')}';
    return '${task.dstDiskId}::$dir';
  }

  Future<void> _run(TransferTask task) async {
    final src = _repoFor(task.srcDiskId);
    final dst = _repoFor(task.dstDiskId);
    if (src == null || dst == null) {
      _update(
        task.id,
        (t) => t.copyWith(
          state: TransferState.failed,
          error: '源盘或目标盘不可用',
          errorKind: TransferErrorKind.unknown,
        ),
      );
      return;
    }
    _update(task.id, (t) => t.copyWith(state: TransferState.running));

    var transferred = task.transferredBytes;
    // move 失败分级依据：已成功写入目标的文件项数。
    var writtenItems = 0;
    // 冲突跳过的源路径，move 收尾删源时必须保留这些项。
    final skippedSrcPaths = <String>{};
    final sw = Stopwatch()..start();
    try {
      for (final item in task.items) {
        _throwIfInterrupted(task.id);
        final outcome = await _transferOne(
          src,
          dst,
          item,
          task.conflictPolicy,
          (delta) {
            _throwIfInterrupted(task.id);
            transferred += delta;
            final secs = sw.elapsedMilliseconds / 1000;
            final speed = secs > 0 ? transferred / secs : 0.0;
            _update(
              task.id,
              (t) => t.copyWith(
                transferredBytes: transferred,
                speed: speed,
                etaSec: speed > 0
                    ? ((t.totalBytes - transferred) / speed).round()
                    : null,
              ),
            );
          },
        );
        switch (outcome) {
          case _TransferOutcome.transferred:
            writtenItems++;
          case _TransferOutcome.skipped:
            skippedSrcPaths.add(item.srcPath);
          case _TransferOutcome.directory:
        }
      }

      // 移动语义：目标完整写入后才删源（DESIGN §6.3）。
      if (task.mode == TransferMode.move) {
        final deleteFailures = <String>[];
        // 进入删源阶段前与每次迭代都检查中断：cancel/pause 落在
        // 删源窗口内时必须停手，剩余源保留。
        _throwIfInterrupted(task.id);
        for (final item in task.items.reversed) {
          _throwIfInterrupted(task.id);
          // 命中跳过策略的项未写入目标，源必须保留；有子孙被跳过的
          // 目录不能递归删除——其中已传输的子文件已被逐项删除，
          // 留下的恰是跳过的文件。
          if (skippedSrcPaths.contains(item.srcPath)) continue;
          if (item.isDirectory &&
              skippedSrcPaths.any((p) => p.startsWith('${item.srcPath}/'))) {
            continue;
          }
          try {
            await src.delete(item.srcPath, isDir: item.isDirectory);
          } catch (_) {
            deleteFailures.add(item.srcPath);
          }
        }
        if (deleteFailures.isNotEmpty) {
          throw _SourceCleanupException(deleteFailures);
        }
      }
      _throwIfInterrupted(task.id);
      _update(
        task.id,
        (t) => t.copyWith(state: TransferState.completed, speed: 0),
      );
    } on _TransferInterrupted {
      // pause/cancel 已经写入任务状态；目标仓库负责清理未完成临时文件。
    } on _SourceCleanupException catch (e) {
      _update(
        task.id,
        (t) => t.copyWith(
          state: TransferState.partial,
          error: '目标已完整写入，但 ${e.paths.length} 个源条目删除失败：${e.paths.join('、')}',
          errorKind: TransferErrorKind.unknown,
          speed: 0,
        ),
      );
    } catch (e) {
      final kind = classifyTransferError(e);
      // 移动失败保留源（DESIGN §6.3）：已写入 ≥1 项才标 partial（目标端
      // 确有完整产物）；零写入的失败标 failed，避免误导用户去"清理"
      // 根本不存在或半成品的目标。
      _update(
        task.id,
        (t) => t.copyWith(
          state: task.mode == TransferMode.move && writtenItems > 0
              ? TransferState.partial
              : TransferState.failed,
          error: e.toString(),
          errorKind: kind,
          speed: 0,
        ),
      );
    }
  }

  Future<_TransferOutcome> _transferOne(
    DiskRepository src,
    DiskRepository dst,
    TransferItem item,
    ConflictPolicy policy,
    void Function(int delta) onProgress,
  ) async {
    if (item.isDirectory) {
      await dst.mkdir(item.dstPath);
      return _TransferOutcome.directory;
    }

    final existing = await _findEntry(dst, item.dstPath);
    var destination = item.dstPath;
    if (existing != null) {
      switch (policy) {
        case ConflictPolicy.overwrite:
          break;
        case ConflictPolicy.skip:
          onProgress(item.size);
          return _TransferOutcome.skipped;
        case ConflictPolicy.keepBoth:
          destination = await _availableCopyPath(dst, item.dstPath);
          break;
        case ConflictPolicy.ask:
          throw StateError('目标已存在：${item.dstPath}，需要先选择冲突处理方式');
      }
    }

    // 流式管道：边读边写，不全量落盘（DESIGN §7.1）。
    final stream = src.read(item.srcPath).map((chunk) {
      onProgress(chunk.length);
      return chunk;
    });
    await dst.write(
      destination,
      stream,
      knownSize: dst.capabilities.writeRequiresFullSize ? item.size : null,
    );
    final written = await _findEntry(dst, destination);
    if (written == null ||
        (written.size != null && written.size != item.size)) {
      throw StateError('目标校验失败：$destination');
    }
    return _TransferOutcome.transferred;
  }

  Future<FileEntry?> _findEntry(DiskRepository repo, String path) async {
    final slash = path.lastIndexOf('/');
    final parent = slash <= 0 ? '/' : path.substring(0, slash);
    String? token;
    do {
      final page = await repo.list(parent, pageToken: token);
      for (final entry in page.entries) {
        if (entry.path == path) return entry;
      }
      token = page.nextToken;
    } while (token != null);
    return null;
  }

  Future<String> _availableCopyPath(DiskRepository repo, String path) async {
    final slash = path.lastIndexOf('/');
    final dir = slash <= 0 ? '' : path.substring(0, slash);
    final name = path.substring(slash + 1);
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final extension = dot > 0 ? name.substring(dot) : '';
    for (var i = 1; ; i++) {
      final suffix = i == 1 ? ' 副本' : ' 副本 $i';
      final candidate = '$dir/$stem$suffix$extension';
      if (await _findEntry(repo, candidate) == null) return candidate;
    }
  }

  void _throwIfInterrupted(String taskId) {
    final current = _tasks.where((t) => t.id == taskId).firstOrNull;
    if (current == null ||
        current.state == TransferState.paused ||
        current.state == TransferState.canceled) {
      throw const _TransferInterrupted();
    }
  }

  void pause(String taskId) => _update(taskId, (t) {
    if (t.state != TransferState.running && t.state != TransferState.queued) {
      return t;
    }
    return t.copyWith(state: TransferState.paused, speed: 0);
  });

  void cancel(String taskId) => _update(taskId, (t) {
    if (!t.isActive) return t;
    return t.copyWith(state: TransferState.canceled, speed: 0);
  });

  void resume(String taskId) {
    if (_activeTaskIds.contains(taskId)) {
      _resumePending.add(taskId);
      return;
    }
    _queuePausedTask(taskId);
    _pump();
  }

  void _queuePausedTask(String taskId) {
    _update(taskId, (t) {
      if (t.state != TransferState.paused) return t;
      return t.copyWith(
        state: TransferState.queued,
        transferredBytes: 0,
        speed: 0,
        etaSec: 0,
        clearError: true,
      );
    });
  }

  void retry(String taskId) {
    _update(taskId, (t) {
      // 仅允许重试已终结的任务；对 running/queued/paused 任务调用
      // 不会重置进度，也不会产生第二个并行运行。
      if (t.isActive) return t;
      return t.copyWith(
        state: TransferState.queued,
        transferredBytes: 0,
        speed: 0,
        etaSec: 0,
        clearError: true,
        retryCount: t.retryCount + 1,
      );
    });
    _pump();
  }

  void clearFinished() {
    _tasks.removeWhere((t) => !t.isActive);
    _emit();
  }

  void _update(String id, TransferTask Function(TransferTask) fn) {
    final i = _tasks.indexWhere((t) => t.id == id);
    if (i < 0) return;
    _tasks[i] = fn(_tasks[i]);
    _emit();
  }

  void dispose() => _controller.close();

  static final TransferTask _none = TransferTask(
    id: '__none__',
    srcDiskId: '',
    dstDiskId: '',
    mode: TransferMode.copy,
    items: const [],
    totalBytes: 0,
    createdAt: DateTime.fromMillisecondsSinceEpoch(0),
  );
}

/// 单个传输项的执行结果，驱动 move 收尾的删源决策（DESIGN §6.3）。
enum _TransferOutcome { transferred, skipped, directory }

class _TransferInterrupted implements Exception {
  const _TransferInterrupted();
}

class _SourceCleanupException implements Exception {
  final List<String> paths;
  const _SourceCleanupException(this.paths);
}
