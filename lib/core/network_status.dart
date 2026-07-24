import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

/// 当前是否为 Android / iOS（传输偏好仅在这些平台生效）。
bool get isMobileTransferPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

Future<bool> isOnWifiNetwork() async {
  if (kIsWeb) return true;
  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) return true;
  final results = await Connectivity().checkConnectivity();
  return results.contains(ConnectivityResult.wifi) ||
      results.contains(ConnectivityResult.ethernet);
}

Future<bool> isOnCellularNetwork() async {
  if (kIsWeb) return false;
  if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
    return false;
  }
  final results = await Connectivity().checkConnectivity();
  return results.contains(ConnectivityResult.mobile);
}
