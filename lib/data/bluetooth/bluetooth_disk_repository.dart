import 'dart:typed_data';

import '../../domain/disk/disk.dart';
import '../../domain/disk/disk_capabilities.dart';
import '../../domain/disk/disk_repository.dart';
import '../../domain/disk/file_entry.dart';
import 'ble_client.dart';
import 'ble_command.dart';
import 'ble_credentials.dart';
import 'ble_protocol.dart';
import 'ble_session.dart';

/// 蓝牙通道盘（DESIGN §3.5）：扁平根目录，GATT 分片读写。
class BluetoothDiskRepository implements DiskRepository {
  @override
  final Disk disk;
  final BleSession _session;
  final BleCredentials _credentials = BleCredentials();

  BluetoothDiskRepository(this.disk, [BleSession? session])
    : _session = session ?? BleSession();

  String get _remoteId => disk.config['remoteId'] as String? ?? '';

  BleClient get _client => _session.client;

  bool get _isConnected =>
      _session.matchesDisk(disk.id) &&
      _client.isConnected &&
      _session.remoteId == _remoteId;

  @override
  DiskCapabilities get capabilities => disk.capabilities;

  Future<void> _ensureConnected() async {
    if (_isConnected) {
      await _ensureAuthenticated();
      return;
    }
    if (_remoteId.isEmpty) {
      throw StateError('蓝牙盘未配置设备 ID');
    }
    final code = await _credentials.readAccessCode(disk.id);
    _session.bind(
      diskId: disk.id,
      remoteId: _remoteId,
      deviceName: disk.config['deviceName'] as String? ?? disk.nickname,
    );
    final ok = await _session.connectTo(_remoteId, accessCode: code);
    if (!ok) {
      throw StateError('蓝牙设备未连接，请靠近对方设备后重试');
    }
    await _ensureAuthenticated();
  }

  /// R7：连接后必须完成连接码认证；缺码时给出可操作提示。
  Future<void> _ensureAuthenticated() async {
    if (_client.isAuthenticated) return;
    final code = await _credentials.readAccessCode(disk.id);
    if (code == null || code.isEmpty) {
      throw StateError('缺少蓝牙连接码，请移除该盘后凭连接码重新添加');
    }
    await _client.authenticate(code);
  }

  @override
  void invalidateCache([String? path]) {}

  @override
  Future<FilePage> list(
    String path, {
    String? pageToken,
    int pageSize = 200,
  }) async {
    await _ensureConnected();
    if (path != '/') {
      return const FilePage([]);
    }
    final remote = await _client.fetchIndex();
    final entries = remote.map((e) {
      return FileEntry(
        diskId: disk.id,
        path: '/${e.name}',
        name: e.name,
        isDir: false,
        size: e.size,
        mtimeUtc: DateTime.fromMillisecondsSinceEpoch(e.mtimeMs, isUtc: true),
      );
    }).toList();
    return FilePage(entries);
  }

  @override
  Future<FileEntry> stat(String path) async {
    final normalized = normalizeBtPath(path);
    if (normalized == '/') {
      throw StateError('请指定文件路径');
    }
    final page = await list('/');
    return page.entries.firstWhere(
      (e) => e.path == normalized,
      orElse: () => throw StateError('文件不存在：$path'),
    );
  }

  @override
  Stream<List<int>> read(String path, {int? offset, int? length}) async* {
    await _ensureConnected();
    if (offset != null && offset > 0) {
      throw UnsupportedError('蓝牙通道不支持随机读');
    }
    final bytes = await _client.readFile(path);
    if (length != null && length < bytes.length) {
      yield bytes.sublist(0, length);
    } else {
      yield bytes;
    }
  }

  @override
  Future<void> write(
    String path,
    Stream<List<int>> data, {
    int? knownSize,
  }) async {
    await _ensureConnected();
    final normalized = normalizeBtPath(path);
    if (knownSize != null && knownSize > BleProtocol.maxFileSizeHint) {
      throw StateError('文件超过蓝牙建议上限 50MB，请改用局域网发送');
    }
    final buf = BytesBuilder(copy: false);
    await for (final chunk in data) {
      buf.add(chunk);
    }
    final bytes = buf.takeBytes();
    if (bytes.length > BleProtocol.maxFileSizeHint) {
      throw StateError('文件超过蓝牙建议上限 50MB，请改用局域网发送');
    }
    await _client.writeFile(normalized, Uint8List.fromList(bytes));
  }

  @override
  Future<void> delete(String path, {bool isDir = false}) async {
    await _ensureConnected();
    if (isDir) {
      throw UnsupportedError('蓝牙盘不支持目录操作');
    }
    await _client.deleteFile(path);
  }

  @override
  Future<void> rename(String from, String to, {bool isDir = false}) async {
    throw UnsupportedError('蓝牙盘不支持重命名');
  }

  @override
  Future<void> mkdir(String path) async {
    throw UnsupportedError('蓝牙盘不支持新建文件夹');
  }

  @override
  Future<bool> probe() async {
    if (_remoteId.isEmpty) return false;
    try {
      await _ensureConnected();
      await _client.fetchIndex();
      return true;
    } catch (_) {
      await _session.disconnect();
      return false;
    }
  }

  @override
  Future<Uint8List?> thumbnail(String path, {int maxEdge = 256}) async => null;
}
