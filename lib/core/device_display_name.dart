import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('com.sdisk.sdisk/device');

/// 局域网共享/发现时展示的设备名（系统设置名或 厂商+型号）。
Future<String> deviceDisplayName() async {
  if (Platform.isAndroid) {
    try {
      final name = await _channel.invokeMethod<String>('getDisplayName');
      if (name != null && name.trim().isNotEmpty) return name.trim();
    } on PlatformException catch (e) {
      debugPrint('deviceDisplayName: $e');
    }
  }
  if (Platform.isIOS) {
    try {
      final name = await _channel.invokeMethod<String>('getDisplayName');
      if (name != null && name.trim().isNotEmpty) return name.trim();
    } on PlatformException catch (_) {}
  }
  return Platform.localHostname;
}
