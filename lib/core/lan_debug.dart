import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'device_display_name.dart';
import 'di.dart';
import '../data/disk/disk_registry.dart';
import '../data/lan/lan_protocol.dart';
import '../data/lan/lan_server.dart';
import '../domain/disk/disk.dart';
import '../domain/transfer/transfer_manager.dart';
import '../domain/transfer/transfer_task.dart';

const _debugToken = '000000';

/// flutter run --dart-define（iOS 模拟器 / 跨平台调试）
const _dartAutoShare = bool.fromEnvironment('sdisk_auto_share');
const _dartAddLanHost = String.fromEnvironment('sdisk_auto_add_lan_host');
const _dartCopyFromLan = String.fromEnvironment('sdisk_auto_copy_from_lan');

/// Debug-only 自动化（Android ADB intent 见 `scripts/lan_adb_e2e.sh`；
/// iOS 模拟器见 `scripts/ios_android_lan_e2e.sh`）：
/// - Android: `--ez sdisk_auto_share true` / `--es sdisk_auto_add_lan_host <ip>`
/// - iOS: `--dart-define=sdisk_auto_share=true` 等
Future<void> setupLanDebugAutomation() async {
  if (!kDebugMode) return;

  const channel = MethodChannel('com.sdisk.sdisk/debug');
  channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'autoStartLanShare':
        return _autoStartLanShare();
      case 'autoAddLanClient':
        final host = call.arguments as String?;
        if (host == null || host.isEmpty) return false;
        return _autoAddLanClient(host);
      case 'autoCopyFromLan':
        final path = call.arguments as String?;
        if (path == null || path.isEmpty) return false;
        return _autoCopyFromLan(path);
      default:
        return null;
    }
  });

  var autoShare = _dartAutoShare;
  var addHost = _dartAddLanHost.trim().isEmpty ? null : _dartAddLanHost.trim();
  var copyPath = _dartCopyFromLan.trim().isEmpty
      ? null
      : _dartCopyFromLan.trim();

  if (Platform.isAndroid) {
    try {
      autoShare =
          await channel.invokeMethod<bool>('getAutoShareIntent') ?? autoShare;
      addHost =
          await channel.invokeMethod<String>('getAutoAddLanHost') ?? addHost;
      copyPath =
          await channel.invokeMethod<String>('getAutoCopyFromLan') ?? copyPath;
    } on PlatformException catch (e) {
      debugPrint('LAN debug intent: $e');
    }
  }

  if (addHost != null && addHost.isEmpty) addHost = null;
  if (copyPath != null && copyPath.isEmpty) copyPath = null;

  if (autoShare) await _autoStartLanShare();
  if (addHost != null) await _autoAddLanClient(addHost);
  if (copyPath != null) await _autoCopyFromLan(copyPath);
}

Future<Map<String, dynamic>> _autoStartLanShare() async {
  final server = getIt<LanServer>();
  if (server.isRunning) {
    return {
      'running': true,
      'ip': await server.currentIp(),
      'port': server.port,
      'token': server.token,
      'name': server.name,
    };
  }

  final Directory root;
  if (Platform.isAndroid) {
    root =
        await getExternalStorageDirectory() ??
        await getApplicationDocumentsDirectory();
  } else {
    root = await getApplicationDocumentsDirectory();
  }

  final name = await deviceDisplayName();
  await server.start(rootPath: root.path, token: _debugToken, name: name);
  debugPrint(
    'LAN debug share: $name @ ${await server.currentIp()}:${server.port} token=${server.token}',
  );
  return {
    'running': true,
    'ip': await server.currentIp(),
    'port': server.port,
    'token': server.token,
    'name': name,
  };
}

Future<bool> _autoAddLanClient(String host) async {
  String nickname = host;
  try {
    final resp = await http
        .get(Uri.http('$host:${LanProtocol.httpPort}', LanProtocol.pPing))
        .timeout(const Duration(seconds: 3));
    if (resp.statusCode == 200) {
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      nickname = body['name'] as String? ?? host;
    }
  } catch (e) {
    debugPrint('LAN debug add: ping failed $e');
    return false;
  }

  await getIt<DiskRegistry>().addLanDisk(
    nickname,
    host,
    LanProtocol.httpPort,
    _debugToken,
  );
  debugPrint('LAN debug add: $nickname @ $host token=$_debugToken');
  return true;
}

Future<bool> _autoCopyFromLan(String path) async {
  final registry = getIt<DiskRegistry>();
  final lans = registry.disks.where((d) => d.type == DiskType.lan).toList();
  if (lans.isEmpty) {
    debugPrint('LAN debug copy: no LAN disk');
    return false;
  }
  final lanDisk = lans.last;

  final local = registry.disks.firstWhere(
    (d) => d.type == DiskType.local,
    orElse: () => registry.disks.first,
  );
  final srcRepo = registry.repoFor(lanDisk.id);
  if (srcRepo == null) return false;

  final entry = await srcRepo.stat(path);
  if (entry.isDir) {
    debugPrint('LAN debug copy: path is directory');
    return false;
  }

  final task = TransferTask(
    id: 't-debug-${DateTime.now().microsecondsSinceEpoch}',
    srcDiskId: lanDisk.id,
    dstDiskId: local.id,
    mode: TransferMode.copy,
    items: [TransferItem(srcPath: path, dstPath: path, size: entry.size ?? 0)],
    totalBytes: entry.size ?? 0,
    conflictPolicy: ConflictPolicy.overwrite,
    createdAt: DateTime.now(),
  );
  final manager = getIt<TransferManager>();
  manager.enqueue(task);
  debugPrint('LAN debug copy: queued $path → ${local.nickname}');

  final done = await _waitTask(task.id);
  debugPrint('LAN debug copy: ${done ? "completed" : "failed/timeout"} $path');
  return done;
}

Future<bool> _waitTask(
  String taskId, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final manager = getIt<TransferManager>();
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    TransferTask? task;
    for (final t in manager.tasks) {
      if (t.id == taskId) {
        task = t;
        break;
      }
    }
    if (task == null) {
      await Future.delayed(const Duration(milliseconds: 200));
      continue;
    }
    if (task.state == TransferState.completed) return true;
    if (task.state == TransferState.failed ||
        task.state == TransferState.canceled ||
        task.state == TransferState.partial) {
      debugPrint('LAN debug copy error: ${task.error}');
      return false;
    }
    await Future.delayed(const Duration(milliseconds: 300));
  }
  return false;
}

/// Debug 固定令牌，供 `scripts/lan_adb_e2e.sh` 使用。
String get lanDebugToken => kDebugMode ? _debugToken : '';
