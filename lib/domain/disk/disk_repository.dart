import 'dart:typed_data';

import 'disk.dart';
import 'disk_capabilities.dart';
import 'file_entry.dart';

/// 盘能力契约（DESIGN §2.2）。所有盘实现统一接口，差异下沉到实现，
/// 并经 [capabilities] 暴露，让上层在调度前选择策略、禁用非法操作。
abstract class DiskRepository {
  Disk get disk;

  DiskCapabilities get capabilities => disk.capabilities;

  /// 分页列目录。[path] 为盘内绝对路径，根为 '/'。
  Future<FilePage> list(String path, {String? pageToken, int pageSize = 200});

  /// 使目录元数据缓存失效；不实现缓存的盘可保持默认空操作。
  void invalidateCache([String? path]) {}

  /// 元数据。
  Future<FileEntry> stat(String path);

  /// 读流。[offset]/[length] 仅在 capabilities.rangeRead 为真时可用。
  Stream<List<int>> read(String path, {int? offset, int? length});

  /// 写流。[knownSize] 在 capabilities.writeRequiresFullSize 时必填（OSS）。
  Future<void> write(String path, Stream<List<int>> data, {int? knownSize});

  /// 删除。[isDir] 用于 OSS 等无真目录的盘判定是否递归删前缀。
  Future<void> delete(String path, {bool isDir = false});

  /// 重命名。[isDir] 用于 OSS 等前缀模拟目录的盘选择递归策略。
  Future<void> rename(String from, String to, {bool isDir = false});

  Future<void> mkdir(String path);

  /// 连通性探测（DESIGN §12.2）。本地盘恒 true。
  Future<bool> probe();

  /// 缩略图获取（可选）。返回 null 表示无服务端缩略图，需本地生成。
  Future<Uint8List?> thumbnail(String path) async => null;
}
