import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../domain/disk/disk.dart';
import '../../domain/disk/disk_repository.dart';
import '../oss/credential_store.dart';
import '../oss/oss_client.dart';
import '../oss/oss_config.dart';
import '../lan/lan_disk_repository.dart';
import '../lan/lan_protocol.dart';
import '../bluetooth/ble_session.dart';
import '../bluetooth/bluetooth_disk_repository.dart';
import '../oss/oss_disk_repository.dart';
import 'disk_store.dart';
import 'local_disk_repository.dart';

/// 盘注册表：持有所有盘及其 Repository 实例（DESIGN §8.2 Data 层）。
///
/// 负责盘的增删改查与 Repository 工厂分发。敏感凭证（OSS AK secret）
/// 经 [CredentialStore] 加密存储，不进 Disk.config。
class DiskRegistry {
  final List<Disk> _disks = [];
  final Map<String, DiskRepository> _repos = {};
  final CredentialStore _credentials = CredentialStore();
  final DiskStore _store = DiskStore();
  final BleSession _bleSession = BleSession();

  List<Disk> get disks => List.unmodifiable(_disks);

  DiskRepository? repoFor(String diskId) => _repos[diskId];

  /// 初始化：加载持久化的盘并重建 Repository；确保默认本地盘存在（DESIGN §3.1/§9）。
  Future<void> bootstrap() async {
    final persisted = await _store.load();
    for (final d in persisted) {
      await _rebuildRepo(d);
    }
    // 默认本地盘兜底
    if (!_disks.any((d) => d.id == 'local-default')) {
      final root = await _defaultLocalRoot();
      _disks.insert(
        0,
        Disk(
          id: 'local-default',
          type: DiskType.local,
          nickname: '本机',
          isDefault: true,
          online: true,
          config: {'rootPath': root},
        ),
      );
      _repos['local-default'] = LocalDiskRepository(_disks.first);
    }
    _disks.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    await _persist();
  }

  /// 重建单个盘的 Repository。OSS 从 Keychain 读取 secret；缺失则跳过 repo（离线）。
  Future<void> _rebuildRepo(Disk disk) async {
    switch (disk.type) {
      case DiskType.local:
        final onlineDisk = disk.copyWith(online: true);
        _disks.add(onlineDisk);
        _repos[disk.id] = LocalDiskRepository(onlineDisk);
        break;
      case DiskType.oss:
        final secret = await _credentials.readSecret(disk.id);
        if (secret != null) {
          final onlineDisk = disk.copyWith(online: true);
          _disks.add(onlineDisk);
          final config = OssConfig.fromConfigMap(disk.config);
          _repos[disk.id] = OssDiskRepository(
            onlineDisk,
            OssClient(config, secret),
          );
        } else {
          _disks.add(disk.copyWith(online: false));
        }
        break;
      case DiskType.lan:
        final onlineDisk = disk.copyWith(online: true);
        _disks.add(onlineDisk);
        final token = await _credentials.readLanToken(disk.id) ?? '';
        _repos[disk.id] = LanDiskRepository(
          onlineDisk,
          host: disk.config['host'] as String,
          port: disk.config['port'] as int? ?? 49110,
          token: token,
        );
        break;
      case DiskType.bluetooth:
        final online = _bleSession.matchesDisk(disk.id);
        _disks.add(disk.copyWith(online: online));
        if (online) {
          _repos[disk.id] = BluetoothDiskRepository(disk, _bleSession);
        }
        break;
    }
  }

  Future<void> _persist() => _store.save(_disks);

  Future<String> _defaultLocalRoot() async {
    // 桌面端用用户家目录起步，移动端用应用文档目录。
    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      return Platform.environment['HOME'] ??
          Platform.environment['USERPROFILE'] ??
          (await getApplicationDocumentsDirectory()).path;
    }
    return (await getApplicationDocumentsDirectory()).path;
  }

  void _register(Disk disk) {
    _disks.add(disk);
    _disks.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    _repos[disk.id] = _createRepo(disk);
  }

  DiskRepository _createRepo(Disk disk) {
    switch (disk.type) {
      case DiskType.local:
        return LocalDiskRepository(disk);
      case DiskType.oss:
      case DiskType.lan:
        throw StateError('${disk.type.label} 盘应通过专用 add 方法注册');
      case DiskType.bluetooth:
        return BluetoothDiskRepository(disk, _bleSession);
    }
  }

  void addLocalDisk(String nickname, String rootPath) {
    final disk = Disk(
      id: 'local-${DateTime.now().microsecondsSinceEpoch}',
      type: DiskType.local,
      nickname: nickname,
      online: true,
      sortOrder: _disks.length,
      config: {'rootPath': rootPath},
    );
    _register(disk);
    _persist();
  }

  /// 测试 OSS 连接（DESIGN §3.1 测试连接）。不落盘，仅验证鉴权与可达性。
  Future<void> testOssConnection(OssConfig config, String secret) async {
    final client = OssClient(config, secret);
    try {
      await client.probe();
    } finally {
      client.close();
    }
  }

  /// 编辑模式下测试：Secret 留空则读 Keychain 中已存凭证。
  Future<void> testOssConnectionForDisk(
    String? diskId,
    OssConfig config, {
    String? secret,
  }) async {
    var resolved = secret?.trim() ?? '';
    if (resolved.isEmpty && diskId != null) {
      resolved = await _credentials.readSecret(diskId) ?? '';
    }
    if (resolved.isEmpty) {
      throw StateError('请填写 AccessKey Secret');
    }
    await testOssConnection(config, resolved);
  }

  /// 添加云盘：secret 加密存储，repo 持会话内 secret（DESIGN §3.2/§11）。
  Future<void> addOssDisk(
    String nickname,
    OssConfig config,
    String secret,
  ) async {
    final id = 'oss-${DateTime.now().microsecondsSinceEpoch}';
    await _credentials.saveSecret(id, secret);
    final disk = Disk(
      id: id,
      type: DiskType.oss,
      nickname: nickname,
      online: true,
      sortOrder: _disks.length,
      config: config.toConfigMap(),
    );
    _disks.add(disk);
    _disks.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    _repos[id] = OssDiskRepository(disk, OssClient(config, secret));
    await _persist();
  }

  /// 添加局域网盘（DESIGN §3.4）。token 加密存储；添加前校验令牌。
  Future<void> addLanDisk(
    String nickname,
    String host,
    int port,
    String token, {
    bool requiresToken = true,
  }) async {
    if (requiresToken && token.isEmpty) {
      throw const HttpException('请输入对方共享面板上显示的访问令牌');
    }
    final ok = await verifyLanAccess(host, port, token);
    if (!ok) {
      throw const HttpException('访问令牌无效或无法连接对方共享');
    }
    final id = 'lan-${DateTime.now().microsecondsSinceEpoch}';
    if (token.isNotEmpty) await _credentials.saveLanToken(id, token);
    final disk = Disk(
      id: id,
      type: DiskType.lan,
      nickname: nickname,
      online: true,
      sortOrder: _disks.length,
      config: {'host': host, 'port': port},
    );
    _disks.add(disk);
    _disks.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    _repos[id] = LanDiskRepository(disk, host: host, port: port, token: token);
    await _persist();
  }

  /// 添加蓝牙盘（DESIGN §3.5）。连接并校验 GATT 服务后持久化。
  Future<void> addBluetoothDisk(
    String nickname,
    String remoteId, {
    required String deviceName,
    int? rssi,
  }) async {
    _bleSession.bind(
      diskId: 'pending',
      remoteId: remoteId,
      deviceName: deviceName,
      rssi: rssi,
    );
    final connected = await _bleSession.connectTo(remoteId);
    if (!connected) {
      await _bleSession.disconnect();
      throw StateError('无法连接蓝牙设备，请确认对方已开启蓝牙共享');
    }
    try {
      await _bleSession.client.fetchIndex();
    } catch (e) {
      await _bleSession.disconnect();
      throw StateError('对端未提供 SDisk 蓝牙服务：$e');
    }

    final id = 'bt-${DateTime.now().microsecondsSinceEpoch}';
    _bleSession.bind(
      diskId: id,
      remoteId: remoteId,
      deviceName: deviceName,
      rssi: rssi,
    );
    final disk = Disk(
      id: id,
      type: DiskType.bluetooth,
      nickname: nickname,
      online: true,
      sortOrder: _disks.length,
      config: {'remoteId': remoteId, 'deviceName': deviceName},
    );
    _disks.add(disk);
    _disks.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    _repos[id] = BluetoothDiskRepository(disk, _bleSession);
    await _persist();
  }

  /// 用令牌试连对方共享（list 根目录），用于添加前校验。
  static Future<bool> verifyLanAccess(
    String host,
    int port,
    String token,
  ) async {
    try {
      final resp = await http
          .get(
            Uri.http('$host:$port', LanProtocol.pList, {'path': '/'}),
            headers: {LanProtocol.tokenHeader: token},
          )
          .timeout(const Duration(seconds: 4));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> remove(String diskId) async {
    final idx = _disks.indexWhere((d) => d.id == diskId);
    if (idx >= 0 &&
        _disks[idx].type == DiskType.bluetooth &&
        _bleSession.diskId == diskId) {
      _bleSession.disconnect();
    }
    _disks.removeWhere((d) => d.id == diskId);
    _repos.remove(diskId);
    await _credentials.deleteSecret(diskId);
    await _credentials.deleteLanToken(diskId);
    await _persist();
  }

  /// 更新 OSS 盘凭证（NEW_UI P1-5，供传输错误卡「去修改密钥」跳转）。
  Future<void> updateOssCredentials(
    String diskId, {
    String? nickname,
    OssConfig? config,
    String? secret,
  }) async {
    final idx = _disks.indexWhere((d) => d.id == diskId);
    if (idx < 0) throw StateError('盘不存在');
    final disk = _disks[idx];
    if (disk.type != DiskType.oss) throw StateError('仅 OSS 盘支持更新凭证');

    final nextConfig = config ?? OssConfig.fromConfigMap(disk.config);
    final nextNick = nickname ?? disk.nickname;
    if (secret != null && secret.isNotEmpty) {
      await _credentials.saveSecret(diskId, secret);
    }
    final storedSecret = await _credentials.readSecret(diskId);
    if (storedSecret == null) throw StateError('未找到已保存的 AccessKey Secret');

    final updated = disk.copyWith(
      nickname: nextNick,
      online: true,
      config: nextConfig.toConfigMap(),
    );
    _disks[idx] = updated;
    _repos[diskId] = OssDiskRepository(
      updated,
      OssClient(nextConfig, storedSecret),
    );
    await _persist();
  }

  /// 探测盘连通性并更新 online 状态（NEW_UI P1-1 离线重连）。
  Future<bool> probe(String diskId) async {
    final idx = _disks.indexWhere((d) => d.id == diskId);
    if (idx < 0) return false;

    final repo = _repos[diskId];
    if (repo != null) {
      final ok = await repo.probe();
      _disks[idx] = _disks[idx].copyWith(online: ok);
      if (!ok) _repos.remove(diskId);
      await _persist();
      return ok;
    }

    final disk = _disks[idx];
    try {
      switch (disk.type) {
        case DiskType.local:
          _disks[idx] = disk.copyWith(online: true);
          _repos[diskId] = LocalDiskRepository(_disks[idx]);
          await _persist();
          return true;
        case DiskType.oss:
          final secret = await _credentials.readSecret(disk.id);
          if (secret == null) return false;
          final config = OssConfig.fromConfigMap(disk.config);
          final client = OssClient(config, secret);
          await client.probe();
          final online = disk.copyWith(online: true);
          _disks[idx] = online;
          _repos[diskId] = OssDiskRepository(online, client);
          await _persist();
          return true;
        case DiskType.lan:
          final token = await _credentials.readLanToken(disk.id) ?? '';
          final host = disk.config['host'] as String;
          final port = disk.config['port'] as int? ?? 49110;
          final ok = await verifyLanAccess(host, port, token);
          if (!ok) return false;
          final online = disk.copyWith(online: true);
          _disks[idx] = online;
          _repos[diskId] = LanDiskRepository(
            online,
            host: host,
            port: port,
            token: token,
          );
          await _persist();
          return true;
        case DiskType.bluetooth:
          final remoteId = disk.config['remoteId'] as String? ?? '';
          if (remoteId.isEmpty) return false;
          _bleSession.bind(
            diskId: diskId,
            remoteId: remoteId,
            deviceName: disk.config['deviceName'] as String? ?? disk.nickname,
          );
          final ok = await _bleSession.connectTo(remoteId);
          if (!ok) {
            _disks[idx] = disk.copyWith(online: false);
            _repos.remove(diskId);
            await _persist();
            return false;
          }
          try {
            await _bleSession.client.fetchIndex();
          } catch (_) {
            await _bleSession.disconnect();
            _disks[idx] = disk.copyWith(online: false);
            _repos.remove(diskId);
            await _persist();
            return false;
          }
          final online = disk.copyWith(online: true);
          _disks[idx] = online;
          _repos[diskId] = BluetoothDiskRepository(online, _bleSession);
          await _persist();
          return true;
      }
    } catch (_) {
      return false;
    }
  }
}
