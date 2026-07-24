import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'ble_protocol.dart';

/// BLE 扫描发现的设备摘要。
class BleDevice {
  final String remoteId;
  final String name;
  final int rssi;

  const BleDevice({
    required this.remoteId,
    required this.name,
    required this.rssi,
  });
}

/// 扫描附近 SDisk BLE 外设（DESIGN §3.5）。仅 Android / iOS 可用。
class BleScanner {
  static bool get supported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<List<BleDevice>> scan({
    Duration timeout = const Duration(seconds: 8),
    bool sdiskOnly = true,
  }) async {
    if (!supported) return [];

    final adapterState = await FlutterBluePlus.adapterState.first;
    if (adapterState != BluetoothAdapterState.on) {
      throw StateError('请先开启系统蓝牙');
    }

    final found = <String, BleDevice>{};
    final sub = FlutterBluePlus.scanResults.listen((results) {
      for (final r in results) {
        if (sdiskOnly) {
          final uuids = r.advertisementData.serviceUuids;
          final hasService = uuids.any(
            (u) => u.toString().toLowerCase() == BleProtocol.serviceUuid,
          );
          if (!hasService) continue;
        }
        final id = r.device.remoteId.str;
        final name = r.device.platformName.isNotEmpty
            ? r.device.platformName
            : r.advertisementData.advName.isNotEmpty
            ? r.advertisementData.advName
            : '未知设备';
        found[id] = BleDevice(remoteId: id, name: name, rssi: r.rssi);
      }
    });

    await FlutterBluePlus.startScan(
      timeout: timeout,
      withServices: sdiskOnly ? [Guid(BleProtocol.serviceUuid)] : [],
    );
    await Future<void>.delayed(timeout);
    await FlutterBluePlus.stopScan();
    await sub.cancel();

    final list = found.values.toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    return list;
  }
}
