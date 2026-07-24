import 'package:flutter/material.dart';

import '../core/format.dart';
import '../core/network_status.dart';
import '../data/settings/settings_store.dart';
import '../domain/disk/disk.dart';

/// 蜂窝流量策略是否适用（P1-6）：仅当传输任一端为 OSS 时才可能消耗
/// 蜂窝流量与产生 OSS 下行计费；本地↔本地、LAN↔任意、蓝牙↔任意均为
/// 免流量传输（DESIGN §12.1），「仅 Wi-Fi / 蜂窝确认」不应拦截。
bool cellularGuardApplies(DiskType srcType, DiskType dstType) =>
    srcType == DiskType.oss || dstType == DiskType.oss;

/// 入队前检查传输偏好（NEW_UI P1-6）。返回 false 表示用户取消或被策略拦截。
///
/// [onWifi] / [onCellular] 可注入网络状态探测，默认走 connectivity_plus，
/// 便于纯逻辑测试。
Future<bool> guardTransferEnqueue(
  BuildContext context,
  AppSettings settings,
  int estimatedBytes, {
  required DiskType srcType,
  required DiskType dstType,
  Future<bool> Function()? onWifi,
  Future<bool> Function()? onCellular,
}) async {
  if (!isMobileTransferPlatform) return true;
  if (!cellularGuardApplies(srcType, dstType)) return true;

  if (settings.wifiOnlyTransfer) {
    final checkWifi = onWifi ?? isOnWifiNetwork;
    final onWifiNetwork = await checkWifi();
    if (!onWifiNetwork) {
      if (!context.mounted) return false;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('需要 Wi-Fi'),
          content: const Text(
            '已开启「仅 Wi-Fi 传输」。请连接 Wi-Fi 后再试，以避免蜂窝流量与 OSS 下行费用。',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('知道了'),
            ),
          ],
        ),
      );
      return false;
    }
  }

  if (settings.confirmOnCellular) {
    final checkCellular = onCellular ?? isOnCellularNetwork;
    final onCellularNetwork = await checkCellular();
    if (onCellularNetwork) {
      if (!context.mounted) return false;
      final sizeLabel = estimatedBytes > 0
          ? formatSize(estimatedBytes)
          : '未知（含目录）';
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('使用移动网络传输？'),
          content: Text(
            '当前走蜂窝网络，预估传输量约 $sizeLabel。\n'
            'OSS 目标盘可能产生下行计费，是否继续？',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('继续传输'),
            ),
          ],
        ),
      );
      if (ok != true) return false;
    }
  }

  return true;
}
