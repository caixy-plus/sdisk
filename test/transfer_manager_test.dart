import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sdisk/domain/disk/disk.dart';
import 'package:sdisk/domain/disk/disk_capabilities.dart';
import 'package:sdisk/domain/disk/disk_repository.dart';
import 'package:sdisk/domain/disk/file_entry.dart';
import 'package:sdisk/domain/transfer/transfer_manager.dart';
import 'package:sdisk/domain/transfer/transfer_planner.dart';
import 'package:sdisk/domain/transfer/transfer_task.dart';

void main() {
  test('retry restarts progress from zero', () async {
    final src = _MemoryRepo(
      'src',
      files: {
        '/a.txt': [1, 2, 3, 4],
      },
    );
    final dst = _MemoryRepo('dst')..failWrites = 1;
    final manager = _manager(src, dst);
    manager.enqueue(_task(size: 4));

    await _waitFor(manager, TransferState.failed);
    expect(manager.tasks.single.transferredBytes, 4);

    manager.retry('task');
    await _waitFor(manager, TransferState.completed);
    expect(manager.tasks.single.transferredBytes, 4);
    expect(manager.tasks.single.progress, 1);
  });

  test('cancel interrupts a running task and is not overwritten', () async {
    final src = _MemoryRepo(
      'src',
      files: {'/a.txt': List.filled(20, 1)},
      readDelay: const Duration(milliseconds: 5),
    );
    final dst = _MemoryRepo('dst');
    final manager = _manager(src, dst);
    manager.enqueue(_task(size: 20));

    await _waitFor(manager, TransferState.running);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    manager.cancel('task');
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(manager.tasks.single.state, TransferState.canceled);
    expect(dst.files, isNot(contains('/a.txt')));
  });

  test('pause can resume from a clean progress baseline', () async {
    final src = _MemoryRepo(
      'src',
      files: {'/a.txt': List.filled(20, 1)},
      readDelay: const Duration(milliseconds: 3),
    );
    final dst = _MemoryRepo('dst');
    final manager = _manager(src, dst);
    manager.enqueue(_task(size: 20));

    await _waitFor(manager, TransferState.running);
    await Future<void>.delayed(const Duration(milliseconds: 15));
    manager.pause('task');
    expect(manager.tasks.single.state, TransferState.paused);
    manager.resume('task');

    await _waitFor(manager, TransferState.completed);
    expect(manager.tasks.single.transferredBytes, 20);
    expect(dst.files['/a.txt'], List.filled(20, 1));
  });

  test('keepBoth preserves an existing destination', () async {
    final src = _MemoryRepo(
      'src',
      files: {
        '/a.txt': [2],
      },
    );
    final dst = _MemoryRepo(
      'dst',
      files: {
        '/a.txt': [1],
      },
    );
    final manager = _manager(src, dst);
    manager.enqueue(_task(size: 1, conflictPolicy: ConflictPolicy.keepBoth));

    await _waitFor(manager, TransferState.completed);
    expect(dst.files['/a.txt'], [1]);
    expect(dst.files['/a 副本.txt'], [2]);
  });

  test('planner emits empty directories', () async {
    final src = _MemoryRepo('src', directories: {'/empty'});
    final items = await TransferPlanner(src).plan([src.entry('/empty')], '/');

    expect(items, hasLength(1));
    expect(items.single.isDirectory, isTrue);
    expect(items.single.dstPath, '/empty');
  });

  test('move writes the destination then deletes the source', () async {
    final src = _MemoryRepo(
      'src',
      files: {
        '/a.txt': [1, 2, 3],
      },
    );
    final dst = _MemoryRepo('dst');
    final manager = _manager(src, dst);
    manager.enqueue(_task(size: 3, mode: TransferMode.move));

    await _waitFor(manager, TransferState.completed);
    expect(dst.files['/a.txt'], [1, 2, 3]);
    expect(src.files, isNot(contains('/a.txt')));
  });

  test('move with skip keeps the skipped source file', () async {
    final src = _MemoryRepo(
      'src',
      files: {
        '/a.txt': [2],
      },
    );
    final dst = _MemoryRepo(
      'dst',
      files: {
        '/a.txt': [1],
      },
    );
    final manager = _manager(src, dst);
    manager.enqueue(
      _task(
        size: 1,
        mode: TransferMode.move,
        conflictPolicy: ConflictPolicy.skip,
      ),
    );

    await _waitFor(manager, TransferState.completed);
    expect(dst.files['/a.txt'], [1]); // 目标保留旧内容
    expect(src.files['/a.txt'], [2]); // 跳过的源文件必须保留
  });

  test('move keeps a directory whose descendant was skipped', () async {
    final src = _MemoryRepo(
      'src',
      directories: {'/dir'},
      files: {
        '/dir/a.txt': [1],
        '/dir/b.txt': [2],
      },
    );
    final dst = _MemoryRepo(
      'dst',
      files: {
        '/dir/a.txt': [9],
      },
    );
    final manager = _manager(src, dst);
    manager.enqueue(
      _task(
        mode: TransferMode.move,
        conflictPolicy: ConflictPolicy.skip,
        items: const [
          TransferItem(
            srcPath: '/dir',
            dstPath: '/dir',
            size: 0,
            isDirectory: true,
          ),
          TransferItem(srcPath: '/dir/a.txt', dstPath: '/dir/a.txt', size: 1),
          TransferItem(srcPath: '/dir/b.txt', dstPath: '/dir/b.txt', size: 1),
        ],
      ),
    );

    await _waitFor(manager, TransferState.completed);
    expect(dst.files['/dir/a.txt'], [9]); // 冲突项保留旧内容
    expect(dst.files['/dir/b.txt'], [2]); // 无冲突子文件正常传输
    expect(src.files, isNot(contains('/dir/b.txt'))); // 已传输子文件被删除
    expect(src.files['/dir/a.txt'], [1]); // 跳过的子文件保留
    expect(src.directories, contains('/dir')); // 有子孙被跳过，目录保留
  });

  test('move marks partial when source cleanup fails', () async {
    final src = _MemoryRepo(
      'src',
      files: {
        '/a.txt': [1, 2],
      },
    )..failDeletes = 1;
    final dst = _MemoryRepo('dst');
    final manager = _manager(src, dst);
    manager.enqueue(_task(size: 2, mode: TransferMode.move));

    await _waitFor(manager, TransferState.partial);
    expect(dst.files['/a.txt'], [1, 2]); // 目标已完整写入
    expect(src.files['/a.txt'], [1, 2]); // 删源失败，源保留
  });

  test('move marks failed when nothing was written', () async {
    final src = _MemoryRepo(
      'src',
      files: {
        '/a.txt': [1, 2],
      },
    )..failReads = 1;
    final dst = _MemoryRepo('dst');
    final manager = _manager(src, dst);
    manager.enqueue(_task(size: 2, mode: TransferMode.move));

    await _waitFor(manager, TransferState.failed);
    expect(dst.files, isNot(contains('/a.txt'))); // 零字节写入
    expect(src.files['/a.txt'], [1, 2]); // 源保留
  });

  test('cancel during move cleanup keeps the remaining sources', () async {
    final src = _MemoryRepo(
      'src',
      files: {
        '/a.txt': [1],
        '/b.txt': [2],
      },
    );
    src.deleteGate = Completer<void>();
    src.deleteStarted = Completer<void>();
    final dst = _MemoryRepo('dst');
    final manager = _manager(src, dst);
    manager.enqueue(
      _task(
        mode: TransferMode.move,
        items: const [
          TransferItem(srcPath: '/a.txt', dstPath: '/a.txt', size: 1),
          TransferItem(srcPath: '/b.txt', dstPath: '/b.txt', size: 1),
        ],
      ),
    );

    // 删源阶段已开始（在途删除等待闸门），此时 cancel 必须中断后续删除。
    await src.deleteStarted!.future.timeout(const Duration(seconds: 2));
    manager.cancel('task');
    src.deleteGate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(manager.tasks.single.state, TransferState.canceled);
    expect(dst.files['/a.txt'], [1]);
    expect(dst.files['/b.txt'], [2]);
    expect(src.files, isNot(contains('/b.txt'))); // 在途删除允许完成
    expect(src.files['/a.txt'], [1]); // 未开始的删除被中断，源保留
  });

  test('retry leaves active tasks untouched', () async {
    final src = _MemoryRepo(
      'src',
      files: {'/a.txt': List.filled(20, 1)},
      readDelay: const Duration(milliseconds: 3),
    );
    final dst = _MemoryRepo('dst');
    final manager = _manager(src, dst);
    manager.enqueue(_task(size: 20));

    // running：retry 不得重置进度或重新入队。
    await _waitFor(manager, TransferState.running);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final running = manager.tasks.single;
    manager.retry('task');
    expect(manager.tasks.single.state, TransferState.running);
    expect(manager.tasks.single.transferredBytes, running.transferredBytes);
    expect(manager.tasks.single.retryCount, 0);

    // paused：retry 同样不生效。
    manager.pause('task');
    expect(manager.tasks.single.state, TransferState.paused);
    final paused = manager.tasks.single;
    manager.retry('task');
    expect(manager.tasks.single.state, TransferState.paused);
    expect(manager.tasks.single.transferredBytes, paused.transferredBytes);
    expect(manager.tasks.single.retryCount, 0);

    // 收尾：恢复后任务正常完成，未被重复入队。
    manager.resume('task');
    await _waitFor(manager, TransferState.completed);
    expect(dst.files['/a.txt'], List.filled(20, 1));
  });

  test(
    'keepBoth tasks to the same destination directory are serialized (R1)',
    () async {
      final src = _MemoryRepo(
        'src',
        files: {
          '/a.txt': [1],
          '/b.txt': [2],
        },
      );
      src.readGate = Completer<void>();
      final dst = _MemoryRepo('dst');
      final manager = _manager(src, dst);
      manager.enqueue(
        _task(
          id: 't1',
          conflictPolicy: ConflictPolicy.keepBoth,
          items: const [
            TransferItem(srcPath: '/a.txt', dstPath: '/x.txt', size: 1),
          ],
        ),
      );
      await _waitForId(manager, 't1', TransferState.running);

      manager.enqueue(
        _task(
          id: 't2',
          conflictPolicy: ConflictPolicy.keepBoth,
          items: const [
            TransferItem(srcPath: '/b.txt', dstPath: '/x.txt', size: 1),
          ],
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      // 目标目录锁被 t1 占用：t2 保持排队，不会并行查重定名。
      expect(
        manager.tasks.firstWhere((t) => t.id == 't2').state,
        TransferState.queued,
      );

      src.readGate!.complete();
      await _waitForId(manager, 't1', TransferState.completed);
      await _waitForId(manager, 't2', TransferState.completed);
      // 串行执行后两份文件落在不同副本名，无覆盖。
      expect(dst.files['/x.txt'], [1]);
      expect(dst.files['/x 副本.txt'], [2]);
    },
  );

  test(
    'tasks to different destination directories run concurrently (R1)',
    () async {
      final src = _MemoryRepo(
        'src',
        files: {
          '/a.txt': [1],
          '/b.txt': [2],
        },
      );
      src.readGate = Completer<void>();
      final dst = _MemoryRepo('dst');
      final manager = _manager(src, dst);
      manager.enqueue(
        _task(
          id: 't1',
          items: const [
            TransferItem(srcPath: '/a.txt', dstPath: '/d1/x.txt', size: 1),
          ],
        ),
      );
      await _waitForId(manager, 't1', TransferState.running);

      manager.enqueue(
        _task(
          id: 't2',
          items: const [
            TransferItem(srcPath: '/b.txt', dstPath: '/d2/x.txt', size: 1),
          ],
        ),
      );
      // 不同目标目录不受 t1 锁影响：t2 立即进入 running。
      await _waitForId(manager, 't2', TransferState.running);

      src.readGate!.complete();
      await _waitForId(manager, 't1', TransferState.completed);
      await _waitForId(manager, 't2', TransferState.completed);
      expect(dst.files['/d1/x.txt'], [1]);
      expect(dst.files['/d2/x.txt'], [2]);
    },
  );
}

TransferManager _manager(_MemoryRepo src, _MemoryRepo dst) {
  return TransferManager.withRepoResolver(
    (id) => id == 'src'
        ? src
        : id == 'dst'
        ? dst
        : null,
  );
}

TransferTask _task({
  String id = 'task',
  int? size,
  ConflictPolicy conflictPolicy = ConflictPolicy.overwrite,
  TransferMode mode = TransferMode.copy,
  List<TransferItem>? items,
}) {
  final effectiveItems =
      items ??
      [TransferItem(srcPath: '/a.txt', dstPath: '/a.txt', size: size!)];
  final totalBytes = effectiveItems.fold<int>(
    0,
    (sum, item) => sum + item.size,
  );
  return TransferTask(
    id: id,
    srcDiskId: 'src',
    dstDiskId: 'dst',
    mode: mode,
    items: effectiveItems,
    totalBytes: totalBytes,
    conflictPolicy: conflictPolicy,
    createdAt: DateTime(2026),
  );
}

Future<void> _waitFor(TransferManager manager, TransferState state) async {
  if (manager.tasks.any((task) => task.state == state)) return;
  await manager.stream
      .firstWhere((tasks) => tasks.any((task) => task.state == state))
      .timeout(const Duration(seconds: 2));
}

Future<void> _waitForId(
  TransferManager manager,
  String id,
  TransferState state,
) async {
  bool hit(TransferTask task) => task.id == id && task.state == state;
  if (manager.tasks.any(hit)) return;
  await manager.stream
      .firstWhere((tasks) => tasks.any(hit))
      .timeout(const Duration(seconds: 2));
}

class _MemoryRepo implements DiskRepository {
  @override
  final Disk disk;
  final Map<String, List<int>> files;
  final Set<String> directories;
  final Duration readDelay;
  int failWrites = 0;
  int failReads = 0;
  int failDeletes = 0;

  /// 删除闸门：delete 被调用时完成 [deleteStarted]，随后挂起直到
  /// [deleteGate] 完成——用于演练"删源阶段被 cancel"的窗口。
  Completer<void>? deleteGate;
  Completer<void>? deleteStarted;

  /// 读取闸门：非空时 read 挂起直到闸门完成——用于演练任务并发窗口（R1）。
  Completer<void>? readGate;

  _MemoryRepo(
    String id, {
    Map<String, List<int>> files = const {},
    Set<String> directories = const {'/'},
    this.readDelay = Duration.zero,
  }) : disk = Disk(id: id, type: DiskType.local, nickname: id, online: true),
       files = {
         for (final entry in files.entries) entry.key: [...entry.value],
       },
       directories = {'/', ...directories};

  @override
  DiskCapabilities get capabilities => DiskCapabilities.local;

  @override
  void invalidateCache([String? path]) {}

  FileEntry entry(String path) => FileEntry(
    diskId: disk.id,
    path: path,
    name: path.split('/').last,
    isDir: directories.contains(path),
    size: files[path]?.length,
  );

  @override
  Future<FilePage> list(
    String path, {
    String? pageToken,
    int pageSize = 200,
  }) async {
    final prefix = path == '/' ? '/' : '$path/';
    final entries = <FileEntry>[];
    for (final candidate in [...directories, ...files.keys]) {
      if (candidate == path || !candidate.startsWith(prefix)) continue;
      if (candidate.substring(prefix.length).contains('/')) continue;
      entries.add(entry(candidate));
    }
    return FilePage(entries);
  }

  @override
  Stream<List<int>> read(String path, {int? offset, int? length}) async* {
    if (failReads > 0) {
      failReads--;
      throw StateError('simulated read failure');
    }
    await readGate?.future;
    final bytes = files[path]!;
    for (final byte in bytes) {
      if (readDelay != Duration.zero) await Future<void>.delayed(readDelay);
      yield [byte];
    }
  }

  @override
  Future<void> write(
    String path,
    Stream<List<int>> data, {
    int? knownSize,
  }) async {
    final bytes = <int>[];
    await for (final chunk in data) {
      bytes.addAll(chunk);
    }
    if (failWrites > 0) {
      failWrites--;
      throw StateError('simulated write failure');
    }
    files[path] = bytes;
  }

  @override
  Future<void> mkdir(String path) async => directories.add(path);

  @override
  Future<void> delete(String path, {bool isDir = false}) async {
    if (deleteStarted != null && !deleteStarted!.isCompleted) {
      deleteStarted!.complete();
    }
    await deleteGate?.future;
    if (failDeletes > 0) {
      failDeletes--;
      throw StateError('simulated delete failure');
    }
    files.remove(path);
    directories.remove(path);
  }

  @override
  Future<void> rename(String from, String to, {bool isDir = false}) async {
    files[to] = files.remove(from)!;
  }

  @override
  Future<FileEntry> stat(String path) async => entry(path);

  @override
  Future<bool> probe() async => true;

  @override
  Future<Uint8List?> thumbnail(String path) async => null;
}
