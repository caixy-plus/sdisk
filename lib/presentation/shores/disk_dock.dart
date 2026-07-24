import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/di.dart';
import '../../data/disk/disk_registry.dart';
import '../../domain/disk/disk.dart';
import '../settings/settings_cubit.dart';
import '../settings/settings_sheet.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';
import '../widgets/disk_avatar.dart';
import '../widgets/status_dot.dart';

/// 盘坞顶栏（NEW_UI P2-1）。
class DiskDock extends StatelessWidget {
  final String leftDiskId;
  final String rightDiskId;
  final VoidCallback onAddDisk;
  final VoidCallback? onQuickSend;

  const DiskDock({
    super.key,
    required this.leftDiskId,
    required this.rightDiskId,
    required this.onAddDisk,
    this.onQuickSend,
  });

  @override
  Widget build(BuildContext context) {
    final registry = getIt<DiskRegistry>();
    final disks = registry.disks;

    return GlassPanel(
      radius: AppDimens.radiusCard,
      level: GlassLevel.card,
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.sp3,
        vertical: AppDimens.sp2,
      ),
      child: Row(
        children: [
          _brandIcon(context),
          const SizedBox(width: AppDimens.sp3),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final d in disks)
                    Padding(
                      padding: const EdgeInsets.only(right: AppDimens.sp2),
                      child: _DiskChip(
                        disk: d,
                        tag: d.id == leftDiskId
                            ? '左岸'
                            : d.id == rightDiskId
                            ? '右岸'
                            : null,
                        onTap: () => _showAssignMenu(context, d),
                      ),
                    ),
                ],
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: '挂载盘',
            onPressed: onAddDisk,
          ),
          if (onQuickSend != null)
            IconButton(
              icon: const Icon(Icons.bolt_rounded),
              tooltip: '快捷送',
              onPressed: onQuickSend,
            ),
          IconButton(
            icon: const Icon(Icons.settings_outlined),
            tooltip: '设置',
            onPressed: () => showSettingsSheet(context),
          ),
        ],
      ),
    );
  }

  Widget _brandIcon(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [context.brandColor, AppColors.gold.withValues(alpha: .9)],
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: const Icon(
        Icons.swap_horiz_rounded,
        color: Colors.white,
        size: 20,
      ),
    );
  }

  void _showAssignMenu(BuildContext context, Disk disk) {
    final cubit = context.read<SettingsCubit>();
    final current = cubit.state;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppDimens.sp3),
          child: GlassPanel(
            radius: AppDimens.radiusSheet,
            level: GlassLevel.overlay,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.north_east),
                  title: Text('设为左岸 · ${disk.nickname}'),
                  onTap: () {
                    cubit.setShoreDiskIds(
                      leftShoreDiskId: disk.id,
                      rightShoreDiskId: current.rightShoreDiskId ?? rightDiskId,
                    );
                    Navigator.pop(ctx);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.south_east),
                  title: Text('设为右岸 · ${disk.nickname}'),
                  onTap: () {
                    cubit.setShoreDiskIds(
                      leftShoreDiskId: current.leftShoreDiskId ?? leftDiskId,
                      rightShoreDiskId: disk.id,
                    );
                    Navigator.pop(ctx);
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

class _DiskChip extends StatelessWidget {
  final Disk disk;
  final String? tag;
  final VoidCallback onTap;

  const _DiskChip({required this.disk, this.tag, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final selected = tag != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimens.sp2,
            vertical: AppDimens.sp1,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
            border: Border.all(
              color: selected
                  ? context.brandColor.withValues(alpha: .75)
                  : Theme.of(context).colorScheme.outline.withValues(alpha: .4),
              width: selected ? 1.5 : 1,
            ),
            color: selected
                ? context.brandColor.withValues(alpha: .08)
                : Colors.transparent,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DiskAvatar(type: disk.type, size: 22),
              const SizedBox(width: AppDimens.sp1),
              Text(disk.nickname, style: const TextStyle(fontSize: 12)),
              const SizedBox(width: AppDimens.sp1),
              StatusDot(online: disk.online, size: 6),
              if (tag != null) ...[
                const SizedBox(width: AppDimens.sp1),
                Text(
                  tag!,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: context.brandColor,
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
