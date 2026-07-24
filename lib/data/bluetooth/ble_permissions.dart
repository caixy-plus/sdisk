import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

/// Android 12+ BLE 运行时权限（P0-8）：扫描 / 连接 / 广播均为 dangerous
/// 权限，flutter_blue_plus 与 ble_peripheral 都不代申请。
/// iOS/桌面由系统处理（Info.plist 已就绪），直接放行。
class BlePermissions {
  static const _required = [
    Permission.bluetoothScan,
    Permission.bluetoothConnect,
    Permission.bluetoothAdvertise,
  ];

  /// 请求全部 BLE 权限，全部授予返回 true。
  static Future<bool> request() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    final statuses = await _required.request();
    return statuses.values.every((s) => s.isGranted);
  }

  /// 任一权限被永久拒绝（此时只能引导用户去系统设置开启）。
  static Future<bool> get permanentlyDenied async {
    if (kIsWeb || !Platform.isAndroid) return false;
    for (final p in _required) {
      if (await p.isPermanentlyDenied) return true;
    }
    return false;
  }
}
