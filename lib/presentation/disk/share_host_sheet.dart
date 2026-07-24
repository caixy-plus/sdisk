import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/device_display_name.dart';
import '../../core/di.dart';
import '../../data/bluetooth/ble_host.dart';
import '../../data/bluetooth/ble_permissions.dart';
import '../../data/lan/lan_server.dart';
import '../theme/glass.dart';

/// 共享本机面板（DESIGN §3.4/§5.6 "共享本机"）：选目录 → 起 HTTP 服务 →
/// 显示 IP/端口/令牌供其它设备接入。
Future<void> showShareHostSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _ShareHostSheet(),
  );
}

class _ShareHostSheet extends StatefulWidget {
  const _ShareHostSheet();

  @override
  State<_ShareHostSheet> createState() => _ShareHostSheetState();
}

class _ShareHostSheetState extends State<_ShareHostSheet> {
  final LanServer _server = getIt<LanServer>();
  final BleHost _bleHost = getIt<BleHost>();
  String? _rootPath;
  String? _ip;
  bool _busy = false;
  bool _skipVerification = false;
  bool _bleBusy = false;

  @override
  void initState() {
    super.initState();
    _initDefaultRoot();
    _syncFromServer();
  }

  /// 面板重开时从单例 [LanServer] 恢复运行中状态（IP、目录）。
  Future<void> _syncFromServer() async {
    if (_server.isRunning) {
      if (_server.sharedRootPath.isNotEmpty) _rootPath = _server.sharedRootPath;
      _ip = _server.cachedIp ?? await _server.currentIp();
    }
    if (_bleHost.isRunning && _bleHost.sharedRootPath.isNotEmpty) {
      _rootPath ??= _bleHost.sharedRootPath;
    }
    if (mounted) setState(() {});
  }

  /// 默认共享一个真实可读目录。Android 的 SAF 目录选择返回 content:// URI，
  /// 不能给 dart:io 服务端用，因此默认用应用可写目录（真实路径）。
  Future<void> _initDefaultRoot() async {
    if (_rootPath != null) return;
    if (_server.isRunning && _server.sharedRootPath.isNotEmpty) {
      if (mounted) setState(() => _rootPath = _server.sharedRootPath);
      return;
    }
    Directory? dir;
    if (Platform.isAndroid) {
      dir =
          await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
    } else {
      dir = await getApplicationDocumentsDirectory();
    }
    if (mounted) setState(() => _rootPath = dir!.path);
  }

  Future<void> _pickFolder() async {
    // 桌面端可选任意目录；Android 的 SAF URI 不可用于 dart:io，忽略非绝对路径。
    final dir = await FilePicker.getDirectoryPath(dialogTitle: '选择要共享的文件夹');
    if (!mounted) return;
    if (dir != null && (dir.startsWith('/') || dir.contains(':\\'))) {
      setState(() => _rootPath = dir);
    } else if (dir != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('该目录不可直接共享（Android 限制），已保留默认目录')),
      );
    }
  }

  String _genToken() {
    final r = Random.secure();
    return List.generate(6, (_) => r.nextInt(10)).join();
  }

  Future<void> _start() async {
    if (_rootPath == null) return;
    setState(() => _busy = true);
    try {
      final token = _skipVerification ? '' : _genToken();
      final deviceName = await deviceDisplayName();
      await _server.start(rootPath: _rootPath!, token: token, name: deviceName);
      _ip = await _server.currentIp();
    } catch (e) {
      // 端口占用等失败（P1-2）：复位 busy 并提示原因。
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('开启共享失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop() async {
    setState(() => _busy = true);
    await _server.stop();
    if (mounted) {
      setState(() {
        _busy = false;
        _ip = null;
      });
    }
  }

  Future<void> _startBle() async {
    if (_rootPath == null || !BleHost.supported) return;
    setState(() => _bleBusy = true);
    try {
      // Android 12+ 需先授予 BLE 运行时权限（P0-8）。
      if (!await BlePermissions.request()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('需要蓝牙权限才能开启蓝牙共享'),
              action: SnackBarAction(
                label: '去设置',
                onPressed: () => openAppSettings(),
              ),
            ),
          );
        }
        return;
      }
      final deviceName = await deviceDisplayName();
      // R7：生成 6 位连接码，对端添加蓝牙盘时须输入。
      await _bleHost.start(
        rootPath: _rootPath!,
        name: deviceName,
        accessCode: _genToken(),
      );
    } catch (e) {
      // 开启失败（P1-2）：复位 busy 并提示原因。
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('开启蓝牙共享失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _bleBusy = false);
    }
  }

  Future<void> _stopBle() async {
    setState(() => _bleBusy = true);
    await _bleHost.stop();
    if (mounted) setState(() => _bleBusy = false);
  }

  @override
  Widget build(BuildContext context) {
    final running = _server.isRunning;
    return AuroraBackground(
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.wifi_tethering,
                    color: running ? Colors.teal : null,
                  ),
                  const SizedBox(width: 8),
                  Text('共享本机', style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '在同一 Wi-Fi 下，其它设备可发现并访问你共享的文件夹。'
                '同时只能共享一个目录。',
                style: TextStyle(
                  fontSize: 11,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              if (!running) ...[
                GlassPanel(
                  radius: 14,
                  onTap: _pickFolder,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.folder_open_rounded),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _rootPath ?? '选择要共享的文件夹',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  title: const Text('跳过验证'),
                  subtitle: const Text(
                    '局域网内无需验证',
                    style: TextStyle(fontSize: 11),
                  ),
                  value: _skipVerification,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _skipVerification = value),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.play_arrow_rounded),
                  label: const Text('开始共享'),
                  onPressed: _rootPath == null || _busy ? null : _start,
                ),
              ] else ...[
                _infoRow(
                  context,
                  '访问地址',
                  '${_ip ?? _server.cachedIp ?? '获取中'}:${_server.port}',
                ),
                _infoRow(
                  context,
                  '访问验证',
                  _server.token.isEmpty ? '无需验证' : _server.token,
                ),
                const SizedBox(height: 8),
                Text(
                  '在另一台设备「添加局域网盘」里会自动发现本机，或手动填入以上地址。',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  icon: const Icon(Icons.stop_rounded),
                  label: const Text('停止共享'),
                  onPressed: _busy ? null : _stop,
                ),
              ],
              if (BleHost.supported) ...[
                const SizedBox(height: 24),
                const Divider(),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      Icons.bluetooth_rounded,
                      color: _bleHost.isRunning ? Colors.deepPurple : null,
                    ),
                    const SizedBox(width: 8),
                    Text('蓝牙共享', style: Theme.of(context).textTheme.titleSmall),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '无网小文件通道（建议 <50MB）。对方在「添加蓝牙盘」中扫描并连接，'
                  '需输入下方连接码。',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                if (!_bleHost.isRunning)
                  FilledButton.tonalIcon(
                    icon: _bleBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.bluetooth_audio_rounded),
                    label: const Text('开启蓝牙共享'),
                    onPressed: _rootPath == null || _bleBusy ? null : _startBle,
                  )
                else ...[
                  _infoRow(context, '连接码', _bleHost.accessCode),
                  Text(
                    '正在广播 SDisk 蓝牙服务，共享目录：\n${_bleHost.sharedRootPath}',
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.bluetooth_disabled_rounded),
                    label: const Text('停止蓝牙共享'),
                    onPressed: _bleBusy ? null : _stopBle,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassPanel(
        radius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SizedBox(width: 72, child: Text(label)),
            Expanded(
              child: Text(
                value,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.copy, size: 16),
              tooltip: '复制',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('已复制')));
              },
            ),
          ],
        ),
      ),
    );
  }
}
