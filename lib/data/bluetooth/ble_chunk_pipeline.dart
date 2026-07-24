import 'dart:async';
import 'dart:typed_data';

import 'ble_command.dart';
import 'ble_protocol.dart';

/// 分片发送 + ACK 等待（可单测，不依赖 BLE 硬件）。
class BleChunkPipeline {
  final Future<void> Function(Uint8List data) send;
  final Stream<Uint8List> notifications;
  final Duration ackTimeout;
  final int maxRetries;

  BleChunkPipeline({
    required this.send,
    required this.notifications,
    this.ackTimeout = const Duration(seconds: 8),
    this.maxRetries = 3,
  });

  /// 逐片发送并等待 ACK。先订阅后发送，避免早到的 ACK 被 broadcast
  /// 流丢弃（R15）。对端可随时用 Error 命令帧主动中止（R7/R13 拒绝路径）。
  Future<void> sendChunks(
    List<BleChunkFrame> frames, {
    void Function(int sequence)? onChunkAcked,
    int startFrom = 0,
  }) async {
    for (var i = startFrom; i < frames.length; i++) {
      final frame = frames[i];
      for (var attempt = 0; attempt < maxRetries; attempt++) {
        final ackFuture = _waitAck(frame.sequence); // 先挂监听
        await send(frame.encode()); // 再发送
        final ack = await ackFuture;
        if (ack != null) {
          onChunkAcked?.call(frame.sequence);
          break;
        }
        if (attempt == maxRetries - 1) {
          throw TimeoutException('等待分片 ${frame.sequence} ACK 超时');
        }
      }
    }
  }

  Future<BleAckFrame?> _waitAck(int sequence) async {
    final completer = Completer<BleAckFrame?>();
    late final StreamSubscription<Uint8List> sub;
    final timer = Timer(ackTimeout, () {
      if (!completer.isCompleted) completer.complete(null);
    });
    sub = notifications.listen((data) {
      final msg = parseTransferMessage(data);
      if (msg is BleTransferAck && msg.ack.ackSequence == sequence) {
        if (!completer.isCompleted) completer.complete(msg.ack);
      } else if (msg is BleTransferCommand &&
          msg.command.opcode == BleCommandFrame.opcodeError) {
        if (!completer.isCompleted) {
          completer.completeError(StateError(msg.command.path));
        }
      }
    });
    try {
      return await completer.future;
    } finally {
      timer.cancel();
      await sub.cancel();
    }
  }
}
