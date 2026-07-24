import 'package:equatable/equatable.dart';

/// 结构化能力声明（DESIGN §2.2）。
///
/// 上层（TransferManager / UI）在调度前查询，据此选择传输策略并禁用非法操作。
/// 五类盘的能力鸿沟（OSS 无真目录、蓝牙无随机读等）通过这里显式暴露，
/// 避免统一接口"漏抽象"。
class DiskCapabilities extends Equatable {
  /// 支持随机读（可 seek）。蓝牙为 false。
  final bool randomRead;

  /// 支持范围读（Range / offset+length）。用于断点续传下行。
  final bool rangeRead;

  /// 重命名是否原子。OSS 为 copy+delete（false），LAN 服务端本地 rename（true）。
  final bool atomicRename;

  /// 是否为真实目录。OSS 为前缀模拟（false）。
  final bool realDirectory;

  /// 支持可续传上行（OSS Multipart / 本地分块 / BLE ACK 分片）。
  final bool resumableUpload;

  /// 支持可续传下行（Range）。
  final bool resumableDownload;

  /// 服务端可生成缩略图。
  final bool serverThumbnail;

  /// 写入需预知完整大小（OSS PutObject 需 Content-Length）。
  final bool writeRequiresFullSize;

  /// 最大并发流。蓝牙为 1。
  final int maxConcurrentStreams;

  /// 单文件大小建议上限（字节）。null 表示无显式限制。蓝牙约 50MB。
  final int? maxFileSizeHint;

  /// 只读盘（如局域网只读共享）。
  final bool isReadOnly;

  /// 传输过程可上报真实进度。File.copy 这类不可中断操作为 false。
  final bool supportsProgress;

  const DiskCapabilities({
    this.randomRead = true,
    this.rangeRead = true,
    this.atomicRename = true,
    this.realDirectory = true,
    this.resumableUpload = true,
    this.resumableDownload = true,
    this.serverThumbnail = false,
    this.writeRequiresFullSize = false,
    this.maxConcurrentStreams = 3,
    this.maxFileSizeHint,
    this.isReadOnly = false,
    this.supportsProgress = true,
  });

  /// 本地磁盘：全能力，真目录，可续传。
  static const local = DiskCapabilities();

  /// 阿里云 OSS：前缀模拟目录、重命名非原子、写需预知大小。
  static const oss = DiskCapabilities(
    atomicRename: false,
    realDirectory: false,
    serverThumbnail: false,
    writeRequiresFullSize: true,
  );

  /// 局域网自定义 HTTP 文件 API：服务端本地 rename、真目录、Range。
  static const lan = DiskCapabilities();

  /// 蓝牙通道：受限——无随机读、单串行、建议 < 50MB。
  static const bluetooth = DiskCapabilities(
    randomRead: false,
    rangeRead: false,
    atomicRename: false,
    realDirectory: false,
    resumableDownload: false,
    maxConcurrentStreams: 1,
    maxFileSizeHint: 50 * 1024 * 1024,
  );

  @override
  List<Object?> get props => [
    randomRead,
    rangeRead,
    atomicRename,
    realDirectory,
    resumableUpload,
    resumableDownload,
    serverThumbnail,
    writeRequiresFullSize,
    maxConcurrentStreams,
    maxFileSizeHint,
    isReadOnly,
    supportsProgress,
  ];
}
