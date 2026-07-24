import 'package:flutter/material.dart';

import '../../domain/disk/disk.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';

/// 空文件夹展示场景（NEW_UI P2 收尾）。
enum FolderEmptyKind { generic, shoreSource, shoreTarget, dropZone }

/// 离线盘占位（DESIGN §12.2）。
class DiskOfflineView extends StatelessWidget {
  final Disk disk;
  final VoidCallback onReconnect;
  final bool compact;

  const DiskOfflineView({
    super.key,
    required this.disk,
    required this.onReconnect,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, hint, steps) = _offlineCopy(disk);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppDimens.sp4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: compact ? 40 : 48, color: context.mutedInkColor),
            const SizedBox(height: AppDimens.sp3),
            Text(
              '「${disk.nickname}」已离线',
              style: Theme.of(context).textTheme.titleSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppDimens.sp2),
            Text(
              hint,
              style: TextStyle(fontSize: 13, color: context.mutedInkColor),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppDimens.sp4),
            FilledButton.tonal(
              onPressed: onReconnect,
              child: const Text('重试连接'),
            ),
            if (steps.isNotEmpty) ...[
              const SizedBox(height: AppDimens.sp4),
              Text(
                '试试下一步',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.mutedInkColor,
                ),
              ),
              const SizedBox(height: AppDimens.sp2),
              ...steps.map(
                (s) => Padding(
                  padding: const EdgeInsets.only(bottom: AppDimens.sp1),
                  child: Text(
                    '· $s',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.mutedInkColor,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static (IconData, String, List<String>) _offlineCopy(Disk disk) {
    switch (disk.type) {
      case DiskType.oss:
        return (
          Icons.cloud_off_rounded,
          '无法连接阿里云 OSS，请检查网络与 AccessKey 权限。',
          ['在设置中确认 Endpoint 与 Bucket', '轻点侧栏盘卡也可重连'],
        );
      case DiskType.lan:
        return (
          Icons.wifi_off_rounded,
          '局域网设备不可达，请确认两台设备在同一网络。',
          ['确认对方已开启「共享本机」', '可尝试手动输入 IP 重新添加'],
        );
      case DiskType.bluetooth:
        return (
          Icons.bluetooth_disabled_rounded,
          '蓝牙通道已断开，请靠近对方设备后重连。',
          ['打开对方设备的蓝牙共享', '建议 <50MB 小文件；大文件请改用局域网'],
        );
      case DiskType.local:
        return (Icons.folder_off_rounded, '本机盘暂时不可用。', ['检查文件夹权限是否仍有效']);
    }
  }
}

/// 空文件夹占位（含「试试下一步」引导）。
class FolderEmptyView extends StatelessWidget {
  final FolderEmptyKind kind;
  final VoidCallback? onAddDisk;

  const FolderEmptyView({
    super.key,
    this.kind = FolderEmptyKind.generic,
    this.onAddDisk,
  });

  @override
  Widget build(BuildContext context) {
    final (icon, title, steps) = _copy(kind);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppDimens.sp4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
            const SizedBox(height: AppDimens.sp3),
            Text(title, textAlign: TextAlign.center),
            if (steps.isNotEmpty) ...[
              const SizedBox(height: AppDimens.sp4),
              Text(
                '试试下一步',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.mutedInkColor,
                ),
              ),
              const SizedBox(height: AppDimens.sp2),
              ...steps.map(
                (s) => Padding(
                  padding: const EdgeInsets.only(bottom: AppDimens.sp1),
                  child: Text(
                    '· $s',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.mutedInkColor,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
            if (onAddDisk != null && kind == FolderEmptyKind.generic) ...[
              const SizedBox(height: AppDimens.sp3),
              TextButton(onPressed: onAddDisk, child: const Text('添加盘')),
            ],
          ],
        ),
      ),
    );
  }

  static (IconData, String, List<String>) _copy(FolderEmptyKind kind) {
    switch (kind) {
      case FolderEmptyKind.shoreSource:
        return (Icons.north_rounded, '这个文件夹是空的', ['在对岸多选文件', '拖入中间的传输河即可发送']);
      case FolderEmptyKind.shoreTarget:
        return (Icons.south_rounded, '接收的文件会出现在这里', ['从上岸选择文件发送', '或使用 ⚡ 快捷送']);
      case FolderEmptyKind.dropZone:
        return (Icons.folder_open_rounded, '空文件夹', ['把文件拖到这里即可复制']);
      case FolderEmptyKind.generic:
        return (
          Icons.folder_open_rounded,
          '这个文件夹是空的',
          ['从其它盘发送文件到这里', '或在本机添加新文件'],
        );
    }
  }
}

/// 首屏非阻断引导条（DESIGN §3.1）。
class AddDiskHintBanner extends StatelessWidget {
  final VoidCallback onAddDisk;
  final VoidCallback? onDismiss;

  const AddDiskHintBanner({super.key, required this.onAddDisk, this.onDismiss});

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      radius: AppDimens.radiusSmall,
      level: GlassLevel.surface,
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.sp3,
        vertical: AppDimens.sp2,
      ),
      child: Row(
        children: [
          Icon(Icons.lightbulb_outline, size: 18, color: context.brandColor),
          const SizedBox(width: AppDimens.sp2),
          Expanded(
            child: Text(
              '还可添加云盘、局域网或蓝牙盘',
              style: TextStyle(fontSize: 12, color: context.mutedInkColor),
            ),
          ),
          TextButton(onPressed: onAddDisk, child: const Text('添加')),
          if (onDismiss != null)
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              onPressed: onDismiss,
              visualDensity: VisualDensity.compact,
            ),
        ],
      ),
    );
  }
}
