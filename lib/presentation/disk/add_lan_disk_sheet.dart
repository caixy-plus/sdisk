import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/di.dart';
import '../../data/disk/disk_registry.dart';
import '../../data/lan/lan_discovery.dart';
import '../theme/app_theme.dart';
import '../theme/glass.dart';
import 'lan_token_dialog.dart';

/// 添加局域网盘（DESIGN §3.4）：UDP 发现列表 + 手动 IP 兜底 + 令牌。
Future<bool?> showAddLanDiskSheet(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _AddLanDiskSheet(),
  );
}

class _AddLanDiskSheet extends StatefulWidget {
  const _AddLanDiskSheet();

  @override
  State<_AddLanDiskSheet> createState() => _AddLanDiskSheetState();
}

class _AddLanDiskSheetState extends State<_AddLanDiskSheet> {
  bool _scanning = false;
  bool _adding = false;
  List<LanPeer> _peers = [];
  final _host = TextEditingController();
  final _port = TextEditingController(text: '49110');
  final _token = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  @override
  void dispose() {
    for (final c in [_host, _port, _token]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() {
      _scanning = true;
      _error = null;
    });
    final found = await LanDiscovery.discover();
    if (!mounted) return;
    setState(() {
      _peers = found;
      _scanning = false;
    });
  }

  Future<void> _promptAndAdd(LanPeer peer) async {
    if (!peer.needsAuth) {
      await _add(peer.name, peer.host, peer.port, '', requiresToken: false);
      return;
    }
    final token = await showLanTokenDialog(
      context,
      deviceName: peer.name,
      host: peer.host,
      port: peer.port,
    );
    if (token == null || !mounted) return;
    await _add(peer.name, peer.host, peer.port, token);
  }

  Future<void> _add(
    String name,
    String host,
    int port,
    String token, {
    bool requiresToken = true,
  }) async {
    setState(() {
      _adding = true;
      _error = null;
    });
    try {
      await getIt<DiskRegistry>().addLanDisk(
        name,
        host,
        port,
        token,
        requiresToken: requiresToken,
      );
      if (mounted) Navigator.pop(context, true);
    } on HttpException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '添加失败：$e');
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return AuroraBackground(
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottom),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.lan_rounded, color: AppColors.lanTeal),
                    const SizedBox(width: 8),
                    Text(
                      '添加局域网共享盘',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    IconButton(
                      icon: _scanning
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh),
                      tooltip: '重新扫描',
                      onPressed: _scanning || _adding ? null : _scan,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '点选发现的设备后需输入对方共享面板上的访问令牌。',
                  style: TextStyle(fontSize: 11, color: context.mutedInkColor),
                ),
                const SizedBox(height: 12),
                if (_scanning && _peers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Center(child: Text('正在扫描局域网…')),
                  )
                else if (_peers.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: Text(
                      '未发现共享设备，可用下方手动添加。',
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  for (final peer in _peers)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: GlassPanel(
                        radius: 14,
                        onTap: _adding ? null : () => _promptAndAdd(peer),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.devices_rounded,
                              color: AppColors.lanTeal,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(peer.name),
                                  Text(
                                    '${peer.host}:${peer.port}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                            if (peer.needsAuth)
                              const Icon(Icons.lock_outline, size: 16),
                            if (!peer.needsAuth)
                              Text(
                                '无需验证',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: context.mutedInkColor,
                                ),
                              ),
                            const Icon(Icons.chevron_right),
                          ],
                        ),
                      ),
                    ),
                const Divider(height: 24),
                Text('手动添加', style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _host,
                        decoration: const InputDecoration(
                          labelText: 'IP 地址',
                          hintText: '192.168.1.23',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _port,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: '端口',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _token,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '访问令牌',
                    hintText: '对方共享面板上的 6 位数字',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: _adding
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.add, size: 18),
                  label: Text(_adding ? '正在验证…' : '手动添加'),
                  onPressed: _adding
                      ? null
                      : () async {
                          final host = _host.text.trim();
                          final port = int.tryParse(_port.text.trim()) ?? 49110;
                          if (host.isEmpty) {
                            setState(() => _error = '请输入 IP 地址');
                            return;
                          }
                          final token = _token.text.trim();
                          if (token.isEmpty) {
                            setState(() => _error = '请输入访问令牌');
                            return;
                          }
                          await _add(host, host, port, token);
                        },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
