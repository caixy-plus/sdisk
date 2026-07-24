import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../domain/disk/disk_capabilities.dart';

import '../../domain/disk/disk.dart';
import '../../domain/disk/disk_repository.dart';
import '../../domain/disk/file_entry.dart';

/// 本地磁盘实现（DESIGN §3.3）。基于 dart:io，恒在线，支持真目录与分块读写。
///
/// 盘内路径以 '/' 为根，映射到 [rootPath] 下的真实文件系统路径。
class LocalDiskRepository implements DiskRepository {
  @override
  final Disk disk;

  LocalDiskRepository(this.disk);

  String get rootPath => disk.config['rootPath'] as String;

  @override
  DiskCapabilities get capabilities => disk.capabilities;

  @override
  void invalidateCache([String? path]) {}

  /// 盘内绝对路径 → 真实 FS 路径，并防止 '..' 穿越（DESIGN §11.3）。
  String _resolve(String diskPath) {
    final normalized = p.normalize('/${diskPath.replaceAll('\\', '/')}');
    final rel = normalized == '/' ? '' : normalized.substring(1);
    final full = p.normalize(p.join(rootPath, rel));
    if (!p.isWithin(rootPath, full) && p.equals(rootPath, full) == false) {
      throw FileSystemException('路径越界', diskPath);
    }
    return full;
  }

  /// 真实 FS 路径 → 盘内绝对路径。
  String _toDiskPath(String fullPath) {
    final rel = p.relative(fullPath, from: rootPath);
    if (rel == '.') return '/';
    return '/${rel.replaceAll(r'\', '/')}';
  }

  @override
  Future<FilePage> list(
    String path, {
    String? pageToken,
    int pageSize = 200,
  }) async {
    final dir = Directory(_resolve(path));
    if (!await dir.exists()) {
      throw FileSystemException('目录不存在', path);
    }
    final entries = <FileEntry>[];
    await for (final entity in dir.list(followLinks: false)) {
      // 损坏的符号链接 stat 会抛异常：跳过该条目，而非整目录列举失败（P1-10）。
      late final FileStat stat;
      try {
        stat = await entity.stat();
      } catch (_) {
        continue;
      }
      final isDir = stat.type == FileSystemEntityType.directory;
      entries.add(
        FileEntry(
          diskId: disk.id,
          path: _toDiskPath(entity.path),
          name: p.basename(entity.path),
          isDir: isDir,
          size: isDir ? null : stat.size,
          mtimeUtc: stat.modified.toUtc(),
        ),
      );
    }
    // 目录优先，再按名排序（默认排序，UI 可覆盖）。
    entries.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return FilePage(entries); // 本地盘一次返回，无分页 token
  }

  @override
  Future<FileEntry> stat(String path) async {
    final full = _resolve(path);
    final stat = await FileStat.stat(full);
    final isDir = stat.type == FileSystemEntityType.directory;
    return FileEntry(
      diskId: disk.id,
      path: path,
      name: p.basename(full),
      isDir: isDir,
      size: isDir ? null : stat.size,
      mtimeUtc: stat.modified.toUtc(),
    );
  }

  @override
  Stream<List<int>> read(String path, {int? offset, int? length}) {
    final file = File(_resolve(path));
    final start = offset ?? 0;
    final end = length == null ? null : start + length;
    return file.openRead(start, end);
  }

  @override
  Future<void> write(
    String path,
    Stream<List<int>> data, {
    int? knownSize,
  }) async {
    final file = File(_resolve(path));
    await file.parent.create(recursive: true);
    // 写入临时 .part 文件，完成后原子重命名（DESIGN §7.2）。
    final tmp = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.part',
    );
    final sink = tmp.openWrite();
    try {
      await sink.addStream(data);
      await sink.flush();
      await sink.close();
      await tmp.rename(file.path);
    } catch (e) {
      await sink.close();
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
  }

  @override
  Future<void> delete(String path, {bool isDir = false}) async {
    final full = _resolve(path);
    final type = await FileSystemEntity.type(full);
    if (type == FileSystemEntityType.directory) {
      await Directory(full).delete(recursive: true);
    } else {
      await File(full).delete();
    }
  }

  @override
  Future<void> rename(String from, String to, {bool isDir = false}) async {
    final fromFull = _resolve(from);
    final toFull = _resolve(to);
    final type = await FileSystemEntity.type(fromFull);
    if (type == FileSystemEntityType.directory) {
      await Directory(fromFull).rename(toFull);
    } else {
      await File(fromFull).rename(toFull);
    }
  }

  @override
  Future<void> mkdir(String path) async {
    await Directory(_resolve(path)).create(recursive: true);
  }

  @override
  Future<bool> probe() async => true; // 本地盘恒在线

  @override
  Future<Uint8List?> thumbnail(String path) async => null;
}
