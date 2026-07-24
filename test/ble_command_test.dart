import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sdisk/data/bluetooth/ble_command.dart';
import 'package:sdisk/data/bluetooth/ble_protocol.dart';

void main() {
  test('command frame round-trip', () {
    final cmd = BleCommandFrame(
      opcode: BleCommandFrame.opcodeWriteStart,
      path: '/hello.txt',
      size: 1024,
    );
    final decoded = BleCommandFrame.decode(cmd.encode());
    expect(decoded?.opcode, BleCommandFrame.opcodeWriteStart);
    expect(decoded?.path, '/hello.txt');
    expect(decoded?.size, 1024);
  });

  test('parse transfer message discriminates frames', () {
    final chunk = BleChunkFrame(
      sequence: 0,
      totalChunks: 1,
      payload: Uint8List.fromList([1, 2]),
    );
    expect(parseTransferMessage(chunk.encode()), isA<BleTransferChunk>());

    const ack = BleAckFrame(3);
    expect(parseTransferMessage(ack.encode()), isA<BleTransferAck>());

    final cmd = BleCommandFrame(
      opcode: BleCommandFrame.opcodeRead,
      path: '/a.bin',
    );
    expect(parseTransferMessage(cmd.encode()), isA<BleTransferCommand>());
  });

  test('normalizeBtPath rejects traversal', () {
    expect(normalizeBtPath('/file.txt'), '/file.txt');
    expect(() => normalizeBtPath('/a/b'), throwsArgumentError);
    expect(() => normalizeBtPath('/..'), throwsArgumentError);
  });

  test('Read 帧携带 maxPayload（P0-3 协商）', () {
    final cmd = BleCommandFrame(
      opcode: BleCommandFrame.opcodeRead,
      path: '/a.bin',
      maxPayload: 480,
    );
    final decoded = BleCommandFrame.decode(cmd.encode());
    expect(decoded?.opcode, BleCommandFrame.opcodeRead);
    expect(decoded?.maxPayload, 480);
    expect(decoded?.size, isNull);
    expect(decoded?.resumeFrom, 0);
  });

  test('WriteStart 帧携带 resumeFrom（R13）', () {
    final cmd = BleCommandFrame(
      opcode: BleCommandFrame.opcodeWriteStart,
      path: '/a.bin',
      size: 2048,
      resumeFrom: 3,
    );
    final decoded = BleCommandFrame.decode(cmd.encode());
    expect(decoded?.size, 2048);
    expect(decoded?.resumeFrom, 3);
  });

  test('v1 旧帧兼容：Read 缺省 maxPayload、WriteStart 缺省 resumeFrom', () {
    final path = utf8.encode('/a.bin');

    // v1 Read：无尾字段。
    final readBuf = ByteData(5 + path.length);
    readBuf.setUint16(0, BleCommandFrame.magic);
    readBuf.setUint8(2, BleCommandFrame.opcodeRead);
    readBuf.setUint16(3, path.length);
    readBuf.buffer.asUint8List().setRange(5, 5 + path.length, path);
    final read = BleCommandFrame.decode(readBuf.buffer.asUint8List());
    expect(read?.maxPayload, isNull);

    // v1 WriteStart：仅 size(8) 尾字段。
    final wsBuf = ByteData(5 + path.length + 8);
    wsBuf.setUint16(0, BleCommandFrame.magic);
    wsBuf.setUint8(2, BleCommandFrame.opcodeWriteStart);
    wsBuf.setUint16(3, path.length);
    wsBuf.buffer.asUint8List().setRange(5, 5 + path.length, path);
    ByteData.sublistView(
      wsBuf.buffer.asUint8List(),
      5 + path.length,
    ).setUint64(0, 100);
    final ws = BleCommandFrame.decode(wsBuf.buffer.asUint8List());
    expect(ws?.size, 100);
    expect(ws?.resumeFrom, 0);
  });

  test('Auth / AuthResult / Error 命令帧 round-trip（R7）', () {
    final auth = BleCommandFrame(
      opcode: BleCommandFrame.opcodeAuth,
      path: '123456',
    );
    final decodedAuth = BleCommandFrame.decode(auth.encode());
    expect(decodedAuth?.opcode, BleCommandFrame.opcodeAuth);
    expect(decodedAuth?.path, '123456');

    final result = BleCommandFrame(
      opcode: BleCommandFrame.opcodeAuthResult,
      path: 'ok',
    );
    expect(BleCommandFrame.decode(result.encode())?.path, 'ok');

    final error = BleCommandFrame(
      opcode: BleCommandFrame.opcodeError,
      path: '未认证：请先发送连接码',
    );
    expect(BleCommandFrame.decode(error.encode())?.path, '未认证：请先发送连接码');
  });

  test('未认证门禁：仅放行 Auth 命令（R7）', () {
    final auth = BleTransferCommand(
      BleCommandFrame(opcode: BleCommandFrame.opcodeAuth, path: '123456'),
    );
    expect(bleMessageAllowedBeforeAuth(auth), isTrue);

    final read = BleTransferCommand(
      BleCommandFrame(opcode: BleCommandFrame.opcodeRead, path: '/a.bin'),
    );
    expect(bleMessageAllowedBeforeAuth(read), isFalse);

    final chunk = BleTransferChunk(
      BleChunkFrame(sequence: 0, totalChunks: 1, payload: Uint8List(0)),
    );
    expect(bleMessageAllowedBeforeAuth(chunk), isFalse);

    expect(
      bleMessageAllowedBeforeAuth(BleTransferAck(const BleAckFrame(0))),
      isFalse,
    );
  });
}
