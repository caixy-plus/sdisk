import 'dart:convert';
import 'dart:typed_data';

/// SDisk BLE GATT 协议常量（DESIGN §3.5 / §7.2）。
abstract final class BleProtocol {
  /// 自定义 GATT 服务 UUID（128-bit）。
  static const serviceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e';

  /// 文件索引特征（对端可读 JSON 目录列表）。
  static const fileIndexCharUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';

  /// 分片传输特征（write + notify ACK）。
  static const transferCharUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';

  /// 单分片负载的协议上限（字节）。实际切片尺寸按 ATT MTU 动态协商，
  /// 见 [effectiveChunkPayload]（P0-3：512+10 字节帧头会超出 min(MTU-3, 512)）。
  static const maxChunkPayload = 512;

  /// 分片帧头字节数：magic(2) + seq(4) + total(4)。
  static const chunkHeaderSize = 10;

  /// 对端未告知接收能力时的保守分片负载（对应 iOS 常见 MTU 185：185-3-10）。
  static const defaultChunkPayload = 172;

  /// 建议单文件上限（与 DiskCapabilities.bluetooth 一致）。
  static const maxFileSizeHint = 50 * 1024 * 1024;
}

/// 分片帧：magic(2) + seq(4) + total(4) + payload。
class BleChunkFrame {
  static const magic = 0x5344; // 'SD'

  final int sequence;
  final int totalChunks;
  final Uint8List payload;

  const BleChunkFrame({
    required this.sequence,
    required this.totalChunks,
    required this.payload,
  });

  Uint8List encode() {
    if (payload.length > BleProtocol.maxChunkPayload) {
      throw ArgumentError('payload exceeds ${BleProtocol.maxChunkPayload}');
    }
    final buf = ByteData(10 + payload.length);
    buf.setUint16(0, magic);
    buf.setUint32(2, sequence);
    buf.setUint32(6, totalChunks);
    final out = buf.buffer.asUint8List();
    out.setRange(10, 10 + payload.length, payload);
    return out;
  }

  static BleChunkFrame? decode(Uint8List data) {
    if (data.length < 10) return null;
    final buf = ByteData.sublistView(data);
    if (buf.getUint16(0) != magic) return null;
    final seq = buf.getUint32(2);
    final total = buf.getUint32(6);
    return BleChunkFrame(
      sequence: seq,
      totalChunks: total,
      payload: Uint8List.sublistView(data, 10),
    );
  }
}

/// ACK 帧：magic(2) + ackSeq(4)。
class BleAckFrame {
  static const magic = 0x4143; // 'AC'

  final int ackSequence;

  const BleAckFrame(this.ackSequence);

  Uint8List encode() {
    final buf = ByteData(6);
    buf.setUint16(0, magic);
    buf.setUint32(2, ackSequence);
    return buf.buffer.asUint8List();
  }

  static BleAckFrame? decode(Uint8List data) {
    if (data.length < 6) return null;
    final buf = ByteData.sublistView(data);
    if (buf.getUint16(0) != magic) return null;
    return BleAckFrame(buf.getUint32(2));
  }
}

/// 将字节流切分为固定大小分片序列。
List<BleChunkFrame> chunkBytes(
  Uint8List data, {
  int chunkSize = BleProtocol.maxChunkPayload,
}) {
  if (chunkSize < 1 || chunkSize > BleProtocol.maxChunkPayload) {
    throw ArgumentError(
      'chunkSize 超出协议范围 1..${BleProtocol.maxChunkPayload}：$chunkSize',
    );
  }
  if (data.isEmpty) {
    return [BleChunkFrame(sequence: 0, totalChunks: 1, payload: Uint8List(0))];
  }
  final total = (data.length + chunkSize - 1) ~/ chunkSize;
  final frames = <BleChunkFrame>[];
  for (var i = 0; i < total; i++) {
    final start = i * chunkSize;
    final end = (start + chunkSize).clamp(0, data.length);
    frames.add(
      BleChunkFrame(
        sequence: i,
        totalChunks: total,
        payload: Uint8List.sublistView(data, start, end),
      ),
    );
  }
  return frames;
}

/// 从分片序列重组字节（按 sequence 排序）。
/// 校验 totalChunks 一致、分片连续无缺失，畸形输入抛 [StateError]（P1-3）。
Uint8List assembleChunks(List<BleChunkFrame> frames) {
  if (frames.isEmpty) return Uint8List(0);
  final sorted = [...frames]..sort((a, b) => a.sequence.compareTo(b.sequence));
  final total = sorted.first.totalChunks;
  if (total < 1 || sorted.length != total) {
    throw StateError('分片不完整：${sorted.length}/$total');
  }
  final buf = BytesBuilder();
  for (var i = 0; i < total; i++) {
    final frame = sorted[i];
    if (frame.totalChunks != total || frame.sequence != i) {
      throw StateError('分片序列不连续或不一致：第 $i 片（共 $total 片）');
    }
    buf.add(frame.payload);
  }
  return buf.takeBytes();
}

/// 由协商后的 ATT MTU 计算有效分片负载（P0-3）：
/// min(MTU-3-帧头, 协议上限 512)，下限保护为 1。
int effectiveChunkPayload(int mtu) {
  final payload = mtu - 3 - BleProtocol.chunkHeaderSize;
  if (payload < 1) return 1;
  return payload > BleProtocol.maxChunkPayload
      ? BleProtocol.maxChunkPayload
      : payload;
}

/// 对端文件索引条目（JSON 数组元素）。
class BleRemoteEntry {
  final String name;
  final bool isDir;
  final int size;
  final int mtimeMs;

  const BleRemoteEntry({
    required this.name,
    required this.isDir,
    this.size = 0,
    this.mtimeMs = 0,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'isDir': isDir,
    'size': size,
    'mtime': mtimeMs,
  };

  factory BleRemoteEntry.fromJson(Map<String, dynamic> json) => BleRemoteEntry(
    name: json['name'] as String,
    isDir: json['isDir'] as bool? ?? false,
    size: json['size'] as int? ?? 0,
    mtimeMs: json['mtime'] as int? ?? 0,
  );
}

String encodeFileIndex(List<BleRemoteEntry> entries) =>
    jsonEncode(entries.map((e) => e.toJson()).toList());

List<BleRemoteEntry> decodeFileIndex(String json) {
  final list = jsonDecode(json) as List<dynamic>;
  return list
      .map((e) => BleRemoteEntry.fromJson(e as Map<String, dynamic>))
      .toList();
}
