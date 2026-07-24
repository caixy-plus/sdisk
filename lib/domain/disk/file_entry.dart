import 'package:equatable/equatable.dart';

/// 文件/目录条目（DESIGN §9）。兼容 OSS 前缀模拟目录（[isPrefix]）。
class FileEntry extends Equatable {
  final String diskId;

  /// 盘内绝对路径，统一以 '/' 分隔，目录不以 '/' 结尾（根为 '/'）。
  final String path;
  final String name;
  final bool isDir;

  /// OSS CommonPrefix 推导出的"伪目录"。真目录为 false。
  final bool isPrefix;

  /// 字节数。目录为 null。
  final int? size;

  /// 修改时间，统一以 UTC 存储，显示时转本地时区（DESIGN §13.4）。
  final DateTime? mtimeUtc;
  final String? mime;
  final String? etag;
  final String? storageClass;

  const FileEntry({
    required this.diskId,
    required this.path,
    required this.name,
    required this.isDir,
    this.isPrefix = false,
    this.size,
    this.mtimeUtc,
    this.mime,
    this.etag,
    this.storageClass,
  });

  @override
  List<Object?> get props => [
    diskId,
    path,
    name,
    isDir,
    isPrefix,
    size,
    mtimeUtc,
    mime,
    etag,
    storageClass,
  ];
}

/// 分页列目录结果（DESIGN §2.2，支持 OSS 上万对象的分页）。
class FilePage {
  final List<FileEntry> entries;

  /// 下一页 token，null 表示已到末页。
  final String? nextToken;

  const FilePage(this.entries, {this.nextToken});

  bool get hasMore => nextToken != null;
}
