import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sdisk/data/bluetooth/ble_chunk_pipeline.dart';
import 'package:sdisk/data/bluetooth/ble_command.dart';
import 'package:sdisk/data/bluetooth/ble_protocol.dart';

void main() {
  test('先订阅后发送：发送途中即达的 ACK 不丢失（R15）', () async {
    final notifications = StreamController<Uint8List>.broadcast();
    addTearDown(notifications.close);
    final pipeline = BleChunkPipeline(
      send: (data) async {
        // 对端在 send 返回前即回 ACK；broadcast 流下只有先挂监听才能收到。
        final frame = BleChunkFrame.decode(data)!;
        notifications.add(BleAckFrame(frame.sequence).encode());
      },
      notifications: notifications.stream,
      ackTimeout: const Duration(milliseconds: 50),
      maxRetries: 1,
    );
    final frames = chunkBytes(
      Uint8List.fromList(List.generate(100, (i) => i)),
      chunkSize: 32,
    );
    final acked = <int>[];
    await pipeline.sendChunks(frames, onChunkAcked: acked.add);
    expect(acked, [for (var i = 0; i < frames.length; i++) i]);
  });

  test('ACK 超时按 maxRetries 重试后抛 TimeoutException', () async {
    final notifications = StreamController<Uint8List>.broadcast();
    addTearDown(notifications.close);
    var sends = 0;
    final pipeline = BleChunkPipeline(
      send: (data) async => sends++,
      notifications: notifications.stream,
      ackTimeout: const Duration(milliseconds: 20),
      maxRetries: 2,
    );
    final frames = chunkBytes(Uint8List(10), chunkSize: 8); // 共 2 片
    await expectLater(
      pipeline.sendChunks(frames),
      throwsA(isA<TimeoutException>()),
    );
    // 第一片两次尝试均超时后放弃，不进入第二片。
    expect(sends, 2);
  });

  test('对端 Error 帧立即中止发送（R7/R13 拒绝路径）', () async {
    final notifications = StreamController<Uint8List>.broadcast();
    addTearDown(notifications.close);
    final pipeline = BleChunkPipeline(
      send: (data) async {
        notifications.add(
          BleCommandFrame(
            opcode: BleCommandFrame.opcodeError,
            path: '断点续传尚未实现，请重新发送完整文件',
          ).encode(),
        );
      },
      notifications: notifications.stream,
      ackTimeout: const Duration(seconds: 5),
    );
    final frames = chunkBytes(Uint8List(4), chunkSize: 4);
    await expectLater(
      pipeline.sendChunks(frames),
      throwsA(
        isA<StateError>().having((e) => e.message, 'message', contains('断点续传')),
      ),
    );
  });
}
