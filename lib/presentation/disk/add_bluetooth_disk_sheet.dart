import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/di.dart';
import '../../data/bluetooth/ble_client.dart';
import '../../data/bluetooth/ble_credentials.dart';
import '../../data/bluetooth/ble_permissions.dart';
import '../../data/bluetooth/ble_scanner.dart';
import '../../data/disk/disk_registry.dart';
import '../../domain/disk/disk.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';

/// 添加蓝牙盘（DESIGN §3.5 / §13.1）：用途说明 + BLE 扫描 + 连接码认证（R7）。
Future<bool?> showAddBluetoothDiskSheet(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => const _AddBluetoothDiskSheet(),
  );
}

class _AddBluetoothDiskSheet extends StatefulWidget {
  const _AddBluetoothDiskSheet();

  @override
  State<_AddBluetoothDiskSheet> createState() => _AddBluetoothDiskSheetState();
}

class _AddBluetoothDiskSheetState extends State<_AddBluetoothDiskSheet> {
  bool _scanning = false;
  bool _adding = false;
  List<BleDevice> _devices = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    if (BleScanner.supported) _scan();
  }

  Future<void> _scan() async {
    // Android 12+ 需先授予 BLE 运行时权限（P0-8）。
    final granted = await BlePermissions.request();
    if (!mounted) return;
    if (!granted) {
      setState(() {
        _scanning = false;
        _error = '需要蓝牙权限才能发现附近设备';
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('需要蓝牙权限才能扫描蓝牙设备'),
          action: SnackBarAction(
            label: '去设置',
            onPressed: () => openAppSettings(),
          ),
        ),
      );
      return;
    }
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      final found = await BleScanner.scan();
      if (!mounted) return;
      setState(() {
        _devices = found;
        _scanning = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _scanning = false;
      });
    }
  }

  Future<void> _add(BleDevice device) async {
    final code = await showDialog<String>(
      context: context,
      builder: (_) => _BleAccessCodeDialog(deviceName: device.name),
    );
    if (code == null || !mounted) return;
    setState(() => _adding = true);
    try {
      // 先用临时连接认证校验连接码（R7），通过后再登记盘。
      final probe = BleClient();
      try {
        await probe.connect(device.remoteId, accessCode: code);
        await probe.fetchIndex();
      } finally {
        await probe.disconnect();
      }
      await getIt<DiskRegistry>().addBluetoothDisk(
        device.name,
        device.remoteId,
        deviceName: device.name,
        rssi: device.rssi,
      );
      // 连接码加密存储（不进 Disk.config），供后续重连认证。
      final added = getIt<DiskRegistry>().disks.lastWhere(
        (d) =>
            d.type == DiskType.bluetooth &&
            d.config['remoteId'] == device.remoteId,
      );
      await BleCredentials().saveAccessCode(added.id, code);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _adding = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return AuroraBackground(
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppDimens.sp4,
            AppDimens.sp4,
            AppDimens.sp4,
            AppDimens.sp4 + bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('添加蓝牙盘', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: AppDimens.sp2),
              GlassPanel(
                radius: AppDimens.radiusSmall,
                level: GlassLevel.surface,
                padding: const EdgeInsets.all(AppDimens.sp3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.bluetooth_rounded,
                          color: context.brandColor,
                        ),
                        const SizedBox(width: AppDimens.sp2),
                        const Expanded(
                          child: Text(
                            '蓝牙通道适合无网小文件（建议 <50MB）',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppDimens.sp2),
                    Text(
                      '需要蓝牙权限以发现附近设备。对方需先在「共享本机」开启蓝牙共享。大文件请优先使用局域网。',
                      style: TextStyle(
                        fontSize: 12,
                        color: context.mutedInkColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppDimens.sp3),
              if (!BleScanner.supported)
                Padding(
                  padding: const EdgeInsets.all(AppDimens.sp4),
                  child: Text(
                    Platform.isMacOS || Platform.isWindows || Platform.isLinux
                        ? '蓝牙盘需在 Android / iOS 真机上添加与使用。'
                        : '当前平台不支持蓝牙扫描。',
                    textAlign: TextAlign.center,
                  ),
                )
              else ...[
                Row(
                  children: [
                    Text(
                      '附近设备',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: context.mutedInkColor,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _scanning ? null : _scan,
                      child: Text(_scanning ? '扫描中…' : '重新扫描'),
                    ),
                  ],
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppDimens.sp2),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.redAccent),
                    ),
                  ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.35,
                  ),
                  child: _scanning && _devices.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : _devices.isEmpty
                      ? const Center(child: Text('未发现蓝牙设备'))
                      : ListView(
                          shrinkWrap: true,
                          children: [
                            for (final d in _devices)
                              ListTile(
                                leading: const Icon(Icons.bluetooth),
                                title: Text(d.name),
                                subtitle: Text('信号 ${d.rssi} dBm'),
                                onTap: _adding ? null : () => _add(d),
                              ),
                          ],
                        ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 输入对方「共享本机」蓝牙共享区显示的 6 位连接码（R7，参照局域网令牌弹窗）。
class _BleAccessCodeDialog extends StatefulWidget {
  final String deviceName;

  const _BleAccessCodeDialog({required this.deviceName});

  @override
  State<_BleAccessCodeDialog> createState() => _BleAccessCodeDialogState();
}

class _BleAccessCodeDialogState extends State<_BleAccessCodeDialog> {
  final _code = TextEditingController();
  final _focus = FocusNode();
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _code.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _submit() {
    final t = _code.text.trim();
    if (t.length != 6) {
      setState(() => _error = '请输入对方「共享本机」面板上显示的 6 位连接码');
      return;
    }
    Navigator.pop(context, t);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('输入连接码'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.deviceName,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          Text(
            '请向对方索要蓝牙连接码（共享本机面板可见）',
            style: TextStyle(fontSize: 12, color: context.mutedInkColor),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _code,
            focusNode: _focus,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 6,
            decoration: InputDecoration(
              labelText: '连接码',
              hintText: '6 位数字',
              counterText: '',
              errorText: _error,
            ),
            onSubmitted: (_) => _submit(),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('连接')),
      ],
    );
  }
}
