import 'dart:convert';
import 'dart:typed_data';

import 'ble_protocol.dart';

/// 控制帧：magic(2) + opcode(1) + pathLen(2) + path + 按 opcode 的可选尾字段。
///
/// 尾字段布局（v2，向前兼容：旧端忽略多余尾字节，新端对缺失尾字段取默认）：
/// - Read：`maxPayload(4)`，中心端可接收的最大分片负载，host 按此切片
///   notify（P0-3：host 无法感知中心端 MTU；缺省时 host 用保守值）。
/// - WriteStart：`size(8)` + `resumeFrom(4)`（R13 止血：>0 时 host 明确
///   拒绝，断点续传属 DESIGN §7.2 里程碑）。
/// - Auth / AuthResult / Error：仅 path，分别为连接码、'ok'/失败原因、
///   可操作的错误描述（R7/R13）。
class BleCommandFrame {
  static const magic = 0x434D; // 'CM'

  static const opcodeList = 1;
  static const opcodeRead = 2;
  static const opcodeWriteStart = 3;
  static const opcodeWriteEnd = 4;
  static const opcodeDelete = 5;
  static const opcodeAuth = 6;
  static const opcodeAuthResult = 7;
  static const opcodeError = 8;

  final int opcode;
  final String path;
  final int? size;

  /// Read 专用：中心端可接收的最大分片负载（字节）。
  final int? maxPayload;

  /// WriteStart 专用：断点续传起始分片（>0 时 host 拒绝，见 R13）。
  final int resumeFrom;

  const BleCommandFrame({
    required this.opcode,
    required this.path,
    this.size,
    this.maxPayload,
    this.resumeFrom = 0,
  }) : assert(
         maxPayload == null || opcode == opcodeRead,
         'maxPayload 仅用于 Read 命令',
       ),
       assert(
         resumeFrom == 0 || opcode == opcodeWriteStart,
         'resumeFrom 仅用于 WriteStart 命令',
       );

  Uint8List encode() {
    final pathBytes = utf8.encode(path);
    final tail =
        (size != null ? 8 : 0) +
        (maxPayload != null ? 4 : 0) +
        (resumeFrom > 0 ? 4 : 0);
    final buf = ByteData(5 + pathBytes.length + tail);
    buf.setUint16(0, magic);
    buf.setUint8(2, opcode);
    buf.setUint16(3, pathBytes.length);
    final out = buf.buffer.asUint8List();
    out.setRange(5, 5 + pathBytes.length, pathBytes);
    var offset = 5 + pathBytes.length;
    if (size != null) {
      ByteData.sublistView(out, offset).setUint64(0, size!);
      offset += 8;
    }
    if (maxPayload != null) {
      ByteData.sublistView(out, offset).setUint32(0, maxPayload!);
      offset += 4;
    }
    if (resumeFrom > 0) {
      ByteData.sublistView(out, offset).setUint32(0, resumeFrom);
    }
    return out;
  }

  static BleCommandFrame? decode(Uint8List data) {
    if (data.length < 5) return null;
    final buf = ByteData.sublistView(data);
    if (buf.getUint16(0) != magic) return null;
    final opcode = buf.getUint8(2);
    final pathLen = buf.getUint16(3);
    if (data.length < 5 + pathLen) return null;
    final path = utf8.decode(data.sublist(5, 5 + pathLen));
    var offset = 5 + pathLen;
    // 尾字段按 opcode 解释；缺失时取默认值，兼容 v1 帧（P0-3/R13）。
    int? size;
    int? maxPayload;
    var resumeFrom = 0;
    if (opcode == opcodeRead) {
      if (data.length >= offset + 4) {
        maxPayload = ByteData.sublistView(data, offset).getUint32(0);
      }
    } else if (opcode == opcodeWriteStart) {
      if (data.length >= offset + 8) {
        size = ByteData.sublistView(data, offset).getUint64(0);
        offset += 8;
        if (data.length >= offset + 4) {
          resumeFrom = ByteData.sublistView(data, offset).getUint32(0);
        }
      }
    } else if (data.length >= offset + 8) {
      // 其它 opcode 保留 v1 的 size 尾字段行为。
      size = ByteData.sublistView(data, offset).getUint64(0);
    }
    return BleCommandFrame(
      opcode: opcode,
      path: path,
      size: size,
      maxPayload: maxPayload,
      resumeFrom: resumeFrom,
    );
  }
}

/// 蓝牙盘路径：扁平命名空间，仅 `/` 或 `/文件名`。
String normalizeBtPath(String path) {
  if (path == '/') return '/';
  final name = path.startsWith('/') ? path.substring(1) : path;
  if (name.isEmpty || name.contains('/') || name.contains('..')) {
    throw ArgumentError('蓝牙盘仅支持根目录下的文件：$path');
  }
  return '/$name';
}

String btFileName(String path) {
  final normalized = normalizeBtPath(path);
  return normalized == '/' ? '' : normalized.substring(1);
}

/// 解析 GATT 通知/写入负载（命令 / 分片 / ACK 之一）。
sealed class BleTransferMessage {}

class BleTransferCommand extends BleTransferMessage {
  final BleCommandFrame command;
  BleTransferCommand(this.command);
}

class BleTransferChunk extends BleTransferMessage {
  final BleChunkFrame chunk;
  BleTransferChunk(this.chunk);
}

class BleTransferAck extends BleTransferMessage {
  final BleAckFrame ack;
  BleTransferAck(this.ack);
}

BleTransferMessage? parseTransferMessage(Uint8List data) {
  if (data.length >= 2) {
    final m = ByteData.sublistView(data).getUint16(0);
    if (m == BleCommandFrame.magic) {
      final cmd = BleCommandFrame.decode(data);
      return cmd == null ? null : BleTransferCommand(cmd);
    }
    if (m == BleChunkFrame.magic) {
      final chunk = BleChunkFrame.decode(data);
      return chunk == null ? null : BleTransferChunk(chunk);
    }
    if (m == BleAckFrame.magic) {
      final ack = BleAckFrame.decode(data);
      return ack == null ? null : BleTransferAck(ack);
    }
  }
  return null;
}

/// 未认证门禁（R7）：认证前 host 只放行 Auth 命令帧，拒绝其它一切消息。
bool bleMessageAllowedBeforeAuth(BleTransferMessage msg) =>
    msg is BleTransferCommand &&
    msg.command.opcode == BleCommandFrame.opcodeAuth;
