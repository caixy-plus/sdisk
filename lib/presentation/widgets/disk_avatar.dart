import 'package:flutter/material.dart';

import '../../domain/disk/disk.dart';
import '../theme/app_theme.dart';

/// 盘类型图标 + 固定装饰色实色圆角底（NEW_UI P0-3，对齐设计稿 `.av`，两主题通用）。
class DiskAvatar extends StatelessWidget {
  final DiskType type;
  final double size;

  const DiskAvatar({super.key, required this.type, this.size = 36});

  DiskAvatar.disk(Disk disk, {super.key, this.size = 36}) : type = disk.type;

  IconData get _icon {
    switch (type) {
      case DiskType.oss:
        return Icons.cloud_rounded;
      case DiskType.local:
        return Icons.storage_rounded;
      case DiskType.lan:
        return Icons.lan_rounded;
      case DiskType.bluetooth:
        return Icons.bluetooth_rounded;
    }
  }

  Color get _color {
    switch (type) {
      case DiskType.oss:
        return AppColors.ossBlue;
      case DiskType.local:
        return AppColors.mutedInk;
      case DiskType.lan:
        return AppColors.lanTeal;
      case DiskType.bluetooth:
        return AppColors.btPurple;
    }
  }

  @override
  Widget build(BuildContext context) {
    final iconSize = size * 0.56;
    final radius = size * 0.28;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: _color,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(_icon, color: Colors.white, size: iconSize),
    );
  }
}
