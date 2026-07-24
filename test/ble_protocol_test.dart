import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sdisk/data/bluetooth/ble_protocol.dart';

void main() {
  test('chunk round-trip', () {
    final data = Uint8List.fromList(List.generate(1200, (i) => i % 256));
    final frames = chunkBytes(data, chunkSize: 512);
    expect(frames.length, 3);
    expect(frames.first.totalChunks, 3);
    final restored = assembleChunks(frames);
    expect(restored, data);
  });

  test('chunk frame encode/decode', () {
    final frame = BleChunkFrame(
      sequence: 2,
      totalChunks: 5,
      payload: Uint8List.fromList([1, 2, 3]),
    );
    final decoded = BleChunkFrame.decode(frame.encode());
    expect(decoded?.sequence, 2);
    expect(decoded?.totalChunks, 5);
    expect(decoded?.payload, frame.payload);
  });

  test('ack frame encode/decode', () {
    const ack = BleAckFrame(42);
    final decoded = BleAckFrame.decode(ack.encode());
    expect(decoded?.ackSequence, 42);
  });

  test('file index json', () {
    const entries = [
      BleRemoteEntry(name: 'a.txt', isDir: false, size: 10),
      BleRemoteEntry(name: 'docs', isDir: true),
    ];
    final json = encodeFileIndex(entries);
    final back = decodeFileIndex(json);
    expect(back.length, 2);
    expect(back.first.name, 'a.txt');
    expect(back.last.isDir, isTrue);
  });

  test('协议层仍拒绝 >512 的单帧（P0-3：512 保留为上限）', () {
    final frame = BleChunkFrame(
      sequence: 0,
      totalChunks: 1,
      payload: Uint8List(BleProtocol.maxChunkPayload + 1),
    );
    expect(frame.encode, throwsArgumentError);
  });

  test('effectiveChunkPayload 按协商 MTU 动态计算（P0-3）', () {
    expect(effectiveChunkPayload(23), 10); // 默认 MTU：23-3-10
    expect(effectiveChunkPayload(185), 172); // iOS 常见 MTU
    expect(effectiveChunkPayload(517), 504); // ATT MTU 上限
    expect(effectiveChunkPayload(4096), BleProtocol.maxChunkPayload); // 封顶
    expect(effectiveChunkPayload(5), 1); // 下限保护
  });

  test('chunkBytes 拒绝非法 chunkSize', () {
    expect(() => chunkBytes(Uint8List(10), chunkSize: 0), throwsArgumentError);
    expect(
      () =>
          chunkBytes(Uint8List(10), chunkSize: BleProtocol.maxChunkPayload + 1),
      throwsArgumentError,
    );
  });

  test('assembleChunks 拒绝缺失/错乱分片（P1-3）', () {
    final data = Uint8List.fromList(List.generate(1000, (i) => i % 256));
    final frames = chunkBytes(data, chunkSize: 512); // 共 2 片
    // 缺失一片
    expect(() => assembleChunks([frames[1]]), throwsStateError);
    // totalChunks 不一致
    expect(
      () => assembleChunks([
        frames[0],
        BleChunkFrame(sequence: 1, totalChunks: 3, payload: frames[1].payload),
      ]),
      throwsStateError,
    );
    // seq 越界 / 不连续
    expect(
      () => assembleChunks([
        frames[0],
        BleChunkFrame(sequence: 3, totalChunks: 2, payload: frames[1].payload),
      ]),
      throwsStateError,
    );
  });
}
