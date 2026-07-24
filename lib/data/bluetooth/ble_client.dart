import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_chunk_pipeline.dart';
import 'ble_command.dart';
import 'ble_protocol.dart';

/// BLE 中心端 GATT 客户端（DESIGN §3.5）。
/// 连接后协商 MTU（P0-3），并以 Auth 帧完成连接码认证（R7）。
class BleClient {
  BluetoothDevice? _device;
  BluetoothCharacteristic? _fileIndexChar;
  BluetoothCharacteristic? _transferChar;
  StreamSubscription<List<int>>? _notifySub;
  final _notifyController = StreamController<Uint8List>.broadcast();

  String? _remoteId;
  bool _connected = false;
  bool _authenticated = false;
  int _chunkPayload = BleProtocol.defaultChunkPayload;

  bool get isConnected => _connected;
  bool get isAuthenticated => _authenticated;
  String? get remoteId => _remoteId;

  /// 协商后的单分片负载（min(MTU-3-帧头, 512)）。
  int get chunkPayload => _chunkPayload;
  Stream<Uint8List> get notifications => _notifyController.stream;

  static bool get supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// 连接对端并发现 GATT 服务；[accessCode] 非空时立即发送 Auth 帧
  /// 作为第一帧完成认证（R7），认证失败断开并抛错。
  Future<bool> connect(String remoteId, {String? accessCode}) async {
    if (!supported) return false;
    if (_connected && _remoteId == remoteId) {
      if (accessCode != null && !_authenticated) await authenticate(accessCode);
      return true;
    }
    await disconnect();

    final adapter = await FlutterBluePlus.adapterState.first;
    if (adapter != BluetoothAdapterState.on) {
      throw StateError('请先开启系统蓝牙');
    }

    final device = BluetoothDevice.fromId(remoteId);
    await device.connect(
      timeout: const Duration(seconds: 15),
      autoConnect: false,
    );
    // 协商 MTU（P0-3）：requestMtu 仅 Android 有效；iOS 由系统自动协商，
    // 协商结果随服务发现上报，故在 discoverServices 之后读实际值。
    if (Platform.isAndroid) {
      try {
        await device.requestMtu(517);
      } catch (_) {}
    }
    final services = await device.discoverServices();
    _chunkPayload = effectiveChunkPayload(device.mtuNow);
    final service = services.firstWhere(
      (s) => s.uuid == Guid(BleProtocol.serviceUuid),
      orElse: () => throw StateError('对端未提供 SDisk 蓝牙服务'),
    );
    _fileIndexChar = service.characteristics.firstWhere(
      (c) => c.uuid == Guid(BleProtocol.fileIndexCharUuid),
    );
    _transferChar = service.characteristics.firstWhere(
      (c) => c.uuid == Guid(BleProtocol.transferCharUuid),
    );
    await _transferChar!.setNotifyValue(true);
    _notifySub = _transferChar!.onValueReceived.listen((data) {
      _notifyController.add(Uint8List.fromList(data));
    });

    _device = device;
    _remoteId = remoteId;
    _connected = true;
    if (accessCode != null) {
      try {
        await authenticate(accessCode);
      } catch (_) {
        await disconnect();
        rethrow;
      }
    }
    return true;
  }

  /// 发送 Auth 帧认证连接码（R7）。失败抛 [StateError]（原因可展示）。
  Future<void> authenticate(String accessCode) async {
    _requireConnected();
    final completer = Completer<String>();
    late final StreamSubscription<Uint8List> sub;
    // 先订阅后发送（R15 同类竞态）。
    sub = notifications.listen((data) {
      final msg = parseTransferMessage(data);
      if (msg is BleTransferCommand &&
          msg.command.opcode == BleCommandFrame.opcodeAuthResult) {
        if (!completer.isCompleted) completer.complete(msg.command.path);
      }
    });
    try {
      await _writeTransfer(
        BleCommandFrame(
          opcode: BleCommandFrame.opcodeAuth,
          path: accessCode,
        ).encode(),
      );
      final result = await completer.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException('蓝牙认证超时'),
      );
      if (result != 'ok') {
        throw StateError(result.isEmpty ? '蓝牙认证失败' : result);
      }
      _authenticated = true;
    } finally {
      await sub.cancel();
    }
  }

  Future<void> disconnect() async {
    await _notifySub?.cancel();
    _notifySub = null;
    if (_device != null) {
      try {
        await _device!.disconnect();
      } catch (_) {}
    }
    _device = null;
    _fileIndexChar = null;
    _transferChar = null;
    _remoteId = null;
    _connected = false;
    _authenticated = false;
    _chunkPayload = BleProtocol.defaultChunkPayload;
  }

  Future<List<BleRemoteEntry>> fetchIndex() async {
    _requireConnected();
    final data = await _fileIndexChar!.read();
    final json = utf8.decode(data);
    return decodeFileIndex(json);
  }

  Future<Uint8List> readFile(String path) async {
    _requireConnected();
    final normalized = normalizeBtPath(path);
    final completer = Completer<Uint8List>();
    final chunks = <int, BleChunkFrame>{};
    int? expectedTotal;
    late final StreamSubscription<Uint8List> sub;
    // 先订阅后发送 Read 命令，避免首片 notify 被 broadcast 流丢弃。
    sub = notifications.listen((data) async {
      final msg = parseTransferMessage(data);
      if (msg is BleTransferCommand &&
          msg.command.opcode == BleCommandFrame.opcodeError) {
        if (!completer.isCompleted) {
          completer.completeError(StateError(msg.command.path));
        }
        await sub.cancel();
        return;
      }
      if (msg is BleTransferChunk) {
        final frame = msg.chunk;
        // 校验 totalChunks 一致且 seq<total，畸形帧直接丢弃（P1-3）。
        final total = expectedTotal ??= frame.totalChunks;
        if (frame.totalChunks != total || frame.sequence >= total) return;
        chunks[frame.sequence] = frame;
        await _writeTransfer(BleAckFrame(frame.sequence).encode());
        if (chunks.length == total) {
          try {
            // assembleChunks 显式校验缺失/错乱分片，不用空断言。
            final bytes = assembleChunks(chunks.values.toList());
            if (!completer.isCompleted) completer.complete(bytes);
          } catch (e) {
            if (!completer.isCompleted) completer.completeError(e);
          }
          await sub.cancel();
        }
      }
    });
    // 告知 host 本端可接收的最大分片负载（P0-3：host 按此切片 notify）。
    await _writeTransfer(
      BleCommandFrame(
        opcode: BleCommandFrame.opcodeRead,
        path: normalized,
        maxPayload: _chunkPayload,
      ).encode(),
    );

    try {
      return await completer.future.timeout(
        const Duration(minutes: 5),
        onTimeout: () => throw TimeoutException('读取文件超时'),
      );
    } finally {
      await sub.cancel();
    }
  }

  /// 写入文件。[startChunk] 是断点续传预留入口（DESIGN §7.2），当前不
  /// 对外暴露：>0 时如实填入 WriteStart 的 resumeFrom，host 会明确拒绝（R13）。
  Future<void> writeFile(
    String path,
    Uint8List data, {
    int startChunk = 0,
    void Function(int lastAckedChunk)? onProgress,
  }) async {
    _requireConnected();
    if (data.length > BleProtocol.maxFileSizeHint) {
      throw StateError('文件超过蓝牙建议上限 50MB');
    }
    final normalized = normalizeBtPath(path);
    await _writeTransfer(
      BleCommandFrame(
        opcode: BleCommandFrame.opcodeWriteStart,
        path: normalized,
        size: data.length,
        resumeFrom: startChunk,
      ).encode(),
    );

    // P0-3：按协商负载切片，单帧 = 10 字节头 + payload ≤ MTU-3。
    final frames = chunkBytes(data, chunkSize: _chunkPayload);
    final pipeline = BleChunkPipeline(
      send: _writeTransfer,
      notifications: notifications,
    );
    await pipeline.sendChunks(
      frames,
      startFrom: startChunk,
      onChunkAcked: onProgress,
    );
    await _writeTransfer(
      BleCommandFrame(
        opcode: BleCommandFrame.opcodeWriteEnd,
        path: normalized,
      ).encode(),
    );
  }

  Future<void> deleteFile(String path) async {
    _requireConnected();
    final normalized = normalizeBtPath(path);
    await _writeTransfer(
      BleCommandFrame(
        opcode: BleCommandFrame.opcodeDelete,
        path: normalized,
      ).encode(),
    );
  }

  Future<void> _writeTransfer(Uint8List data) async {
    await _transferChar!.write(data, withoutResponse: false);
  }

  void _requireConnected() {
    if (!_connected || _transferChar == null) {
      throw StateError('蓝牙未连接');
    }
  }
}
