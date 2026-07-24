import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ble_peripheral/ble_peripheral.dart';
import 'package:flutter/foundation.dart';

import 'ble_command.dart';
import 'ble_file_index.dart';
import 'ble_protocol.dart';

/// BLE 外设 / GATT 服务端（DESIGN §3.5）。共享本机文件夹供对端连入。
/// R7：对端写入的第一帧必须是 Auth（连接码），未认证拒绝其它一切命令。
class BleHost {
  String _rootPath = '';
  String _name = 'SDisk';
  String _accessCode = '';
  bool _running = false;
  Uint8List _indexBytes = Uint8List.fromList(utf8.encode('[]'));
  final _authenticatedDevices = <String>{};

  final _incoming = _IncomingWrite();
  _ReadSession? _readSession;

  bool get isRunning => _running;
  String get sharedRootPath => _rootPath;
  String get name => _name;

  /// 当前共享的连接码（6 位数字），仅供共享面板展示；不写日志。
  String get accessCode => _accessCode;

  static bool get supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> start({
    required String rootPath,
    required String name,
    required String accessCode,
  }) async {
    if (!supported) {
      throw UnsupportedError('蓝牙共享仅支持 Android / iOS');
    }
    if (_running) await stop();
    _rootPath = rootPath;
    _name = name;
    _accessCode = accessCode;
    _authenticatedDevices.clear();
    _refreshIndex();

    await BlePeripheral.initialize();
    await BlePeripheral.clearServices();

    await BlePeripheral.addService(
      BleService(
        uuid: BleProtocol.serviceUuid,
        primary: true,
        characteristics: [
          BleCharacteristic(
            uuid: BleProtocol.fileIndexCharUuid,
            properties: [CharacteristicProperties.read.index],
            value: _indexBytes,
            permissions: [AttributePermissions.readable.index],
          ),
          BleCharacteristic(
            uuid: BleProtocol.transferCharUuid,
            properties: [
              CharacteristicProperties.write.index,
              CharacteristicProperties.notify.index,
            ],
            value: null,
            permissions: [
              AttributePermissions.writeable.index,
              AttributePermissions.readable.index,
            ],
          ),
        ],
      ),
    );

    BlePeripheral.setReadRequestCallback((
      deviceId,
      characteristicId,
      offset,
      value,
    ) {
      if (characteristicId.toLowerCase() ==
          BleProtocol.fileIndexCharUuid.toLowerCase()) {
        _refreshIndex();
        return ReadRequestResult(value: _sliceFrom(_indexBytes, offset));
      }
      return ReadRequestResult(
        value: _sliceFrom(value ?? Uint8List(0), offset),
      );
    });

    BlePeripheral.setWriteRequestCallback((
      deviceId,
      characteristicId,
      offset,
      value,
    ) {
      if (characteristicId.toLowerCase() !=
          BleProtocol.transferCharUuid.toLowerCase()) {
        return WriteRequestResult();
      }
      if (value != null) {
        unawaited(_onTransferWrite(deviceId, value));
      }
      return WriteRequestResult();
    });

    // 对端断开后须重新认证（R7）。
    BlePeripheral.setConnectionStateChangeCallback((deviceId, connected) {
      if (!connected) _authenticatedDevices.remove(deviceId);
    });

    await BlePeripheral.startAdvertising(
      services: [BleProtocol.serviceUuid],
      localName: _name.length > 20 ? _name.substring(0, 20) : _name,
    );
    _running = true;
  }

  Future<void> stop() async {
    if (!_running) return;
    await BlePeripheral.stopAdvertising();
    await BlePeripheral.clearServices();
    _running = false;
    _rootPath = '';
    _name = 'SDisk';
    _accessCode = '';
    _authenticatedDevices.clear();
    _incoming.reset();
    _readSession = null;
  }

  /// Read Blob 支持（P0-4）：中心端读超过 MTU-1 的长特征值会带 offset
  /// 续读，按 offset 返回子串，越界返回空数组。
  Uint8List _sliceFrom(Uint8List bytes, int offset) {
    if (offset <= 0) return bytes;
    if (offset >= bytes.length) return Uint8List(0);
    return Uint8List.sublistView(bytes, offset);
  }

  void _refreshIndex() {
    if (_rootPath.isEmpty) {
      _indexBytes = Uint8List.fromList(utf8.encode('[]'));
    } else {
      _indexBytes = buildFileIndexBytes(_rootPath);
    }
    if (_running) {
      BlePeripheral.updateCharacteristic(
        characteristicId: BleProtocol.fileIndexCharUuid,
        value: _indexBytes,
      );
    }
  }

  Future<void> _onTransferWrite(String deviceId, Uint8List data) async {
    final msg = parseTransferMessage(data);
    if (msg == null) return;

    // R7：未认证前只接受 Auth 命令，其余一律拒绝并告知原因。
    if (!_authenticatedDevices.contains(deviceId) &&
        !bleMessageAllowedBeforeAuth(msg)) {
      await _notifyError(deviceId, '未认证：请先发送连接码');
      return;
    }

    if (msg is BleTransferCommand) {
      await _handleCommand(deviceId, msg.command);
    } else if (msg is BleTransferChunk) {
      await _handleChunk(deviceId, msg.chunk);
    } else if (msg is BleTransferAck) {
      await _handleAck(deviceId, msg.ack);
    }
  }

  Future<void> _handleAuth(String deviceId, String code) async {
    final ok = _accessCode.isNotEmpty && code == _accessCode;
    if (ok) _authenticatedDevices.add(deviceId);
    await _notify(
      deviceId,
      BleCommandFrame(
        opcode: BleCommandFrame.opcodeAuthResult,
        path: ok ? 'ok' : '连接码错误',
      ).encode(),
    );
  }

  Future<void> _handleCommand(String deviceId, BleCommandFrame cmd) async {
    switch (cmd.opcode) {
      case BleCommandFrame.opcodeAuth:
        await _handleAuth(deviceId, cmd.path);
        return;
      case BleCommandFrame.opcodeList:
        _refreshIndex();
        return;
      case BleCommandFrame.opcodeRead:
        await _startRead(deviceId, cmd.path, cmd.maxPayload);
        return;
      case BleCommandFrame.opcodeWriteStart:
        // R13 止血：断点续传尚未实现，明确拒绝而不是清空接收状态后崩溃。
        if (cmd.resumeFrom > 0) {
          _incoming.reset();
          await _notifyError(deviceId, '断点续传尚未实现，请重新发送完整文件');
          return;
        }
        _incoming.start(cmd.path, cmd.size ?? 0);
        return;
      case BleCommandFrame.opcodeWriteEnd:
        await _finishWrite(deviceId);
        return;
      case BleCommandFrame.opcodeDelete:
        await _deleteFile(cmd.path);
        return;
    }
  }

  Future<void> _startRead(String deviceId, String path, int? maxPayload) async {
    final file = File(resolveBtFilePath(_rootPath, path));
    if (!await file.exists()) return;
    final bytes = await file.readAsBytes();
    // P0-3：host 无法感知中心端 MTU，按 client 在 Read 帧中告知的负载切片；
    // 缺省用保守值（对应 iOS 常见 MTU 185）。
    var chunkSize = maxPayload ?? BleProtocol.defaultChunkPayload;
    if (chunkSize < 1) chunkSize = 1;
    if (chunkSize > BleProtocol.maxChunkPayload) {
      chunkSize = BleProtocol.maxChunkPayload;
    }
    final frames = chunkBytes(bytes, chunkSize: chunkSize);
    _readSession = _ReadSession(deviceId: deviceId, frames: frames, next: 0);
    await _sendNextReadChunk();
  }

  Future<void> _sendNextReadChunk() async {
    final session = _readSession;
    if (session == null || session.next >= session.frames.length) {
      _readSession = null;
      return;
    }
    final frame = session.frames[session.next];
    await _notify(session.deviceId, frame.encode());
  }

  Future<void> _handleAck(String deviceId, BleAckFrame ack) async {
    final session = _readSession;
    if (session == null || session.deviceId != deviceId) return;
    if (ack.ackSequence != session.next) return;
    session.next++;
    if (session.next >= session.frames.length) {
      _readSession = null;
      return;
    }
    await _sendNextReadChunk();
  }

  Future<void> _handleChunk(String deviceId, BleChunkFrame frame) async {
    if (!_incoming.active) return;
    // 校验 totalChunks 与首帧一致且 seq<total，畸形分片终止本次写入（P1-3）。
    if (!_incoming.accept(frame)) {
      _incoming.reset();
      await _notifyError(deviceId, '分片畸形，本次写入已取消');
      return;
    }
    await _notify(deviceId, BleAckFrame(frame.sequence).encode());
    if (_incoming.isComplete) {
      await _finishWrite(deviceId);
    }
  }

  Future<void> _finishWrite(String deviceId) async {
    if (!_incoming.active) return;
    final path = _incoming.path!;
    final Uint8List bytes;
    try {
      bytes = _incoming.takeBytes();
    } catch (_) {
      _incoming.reset();
      await _notifyError(deviceId, '分片缺失，本次写入已取消');
      return;
    }
    // 写完比对组装字节数与 WriteStart 声明的 expectedSize，不符丢弃（P1-3）。
    if (bytes.length != _incoming.expectedSize) {
      _incoming.reset();
      await _notifyError(deviceId, '写入不完整，已丢弃');
      return;
    }
    final file = File(resolveBtFilePath(_rootPath, path));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    _incoming.reset();
    _refreshIndex();
  }

  Future<void> _deleteFile(String path) async {
    final file = File(resolveBtFilePath(_rootPath, path));
    if (await file.exists()) await file.delete();
    _refreshIndex();
  }

  Future<void> _notify(String deviceId, Uint8List data) {
    return BlePeripheral.updateCharacteristic(
      characteristicId: BleProtocol.transferCharUuid,
      value: data,
      deviceId: deviceId,
    );
  }

  /// 通过 Error 命令帧把可操作的失败原因送达对端。
  Future<void> _notifyError(String deviceId, String message) {
    return _notify(
      deviceId,
      BleCommandFrame(
        opcode: BleCommandFrame.opcodeError,
        path: message,
      ).encode(),
    );
  }
}

class _IncomingWrite {
  String? path;
  int expectedSize = 0;
  int? _totalChunks;
  final _chunks = <int, BleChunkFrame>{};

  bool get active => path != null;

  void start(String diskPath, int size) {
    path = normalizeBtPath(diskPath);
    expectedSize = size;
    _totalChunks = null;
    _chunks.clear();
  }

  /// 入库前校验：totalChunks 与首帧一致且 seq<total（P1-3）。非法分片返回 false。
  bool accept(BleChunkFrame frame) {
    if (frame.totalChunks < 1) return false;
    final total = _totalChunks ??= frame.totalChunks;
    if (frame.totalChunks != total || frame.sequence >= total) return false;
    _chunks[frame.sequence] = frame;
    return true;
  }

  bool get isComplete {
    if (!active) return false;
    final total = _totalChunks;
    return total != null && _chunks.length == total;
  }

  /// 显式检查缺失分片，不用空断言（P1-3）。
  Uint8List takeBytes() {
    final total = _totalChunks;
    if (total == null) throw StateError('尚未收到分片');
    final frames = <BleChunkFrame>[];
    for (var i = 0; i < total; i++) {
      final frame = _chunks[i];
      if (frame == null) throw StateError('分片缺失：$i/$total');
      frames.add(frame);
    }
    return assembleChunks(frames);
  }

  void reset() {
    path = null;
    expectedSize = 0;
    _totalChunks = null;
    _chunks.clear();
  }
}

class _ReadSession {
  final String deviceId;
  final List<BleChunkFrame> frames;
  int next;

  _ReadSession({
    required this.deviceId,
    required this.frames,
    required this.next,
  });
}
