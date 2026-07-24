import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'ble_command.dart';
import 'ble_protocol.dart';

/// 从共享目录构建 BLE 文件索引（扁平，仅文件）。
Uint8List buildFileIndexBytes(String rootPath) {
  final dir = Directory(rootPath);
  if (!dir.existsSync()) return Uint8List.fromList(utf8.encode('[]'));
  final entries = <BleRemoteEntry>[];
  for (final entity in dir.listSync(followLinks: false)) {
    if (entity is! File) continue;
    final stat = entity.statSync();
    entries.add(
      BleRemoteEntry(
        name: p.basename(entity.path),
        isDir: false,
        size: stat.size,
        mtimeMs: stat.modified.toUtc().millisecondsSinceEpoch,
      ),
    );
  }
  entries.sort((a, b) => a.name.compareTo(b.name));
  return Uint8List.fromList(utf8.encode(encodeFileIndex(entries)));
}

String resolveBtFilePath(String rootPath, String diskPath) {
  final name = btFileName(diskPath);
  if (name.isEmpty) throw ArgumentError('需要文件路径');
  final full = p.normalize(p.join(rootPath, name));
  if (!p.isWithin(rootPath, full) && !p.equals(full, rootPath)) {
    throw FileSystemException('路径越界', diskPath);
  }
  return full;
}
