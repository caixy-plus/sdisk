import 'package:flutter/material.dart';

import '../../core/di.dart';
import '../../data/lan/lan_server.dart';
import '../../domain/disk/disk.dart';
import '../settings/settings_sheet.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';
import '../widgets/disk_avatar.dart';
import '../widgets/section_label.dart';
import '../widgets/status_dot.dart';

/// 侧栏：品牌头、盘列表、添加盘与设置入口（NEW_UI P1-1）。
class AppSidebar extends StatelessWidget {
  final List<Disk> disks;
  final String currentId;
  final void Function(String) onSelect;
  final VoidCallback onAddDisk;
  final void Function(Disk) onDeleteDisk;
  final Future<void> Function(String diskId) onProbe;
  final bool rail;

  /// Compact 抽屉形态：副标题与「共享本机…」入口随抽屉语义变化。
  final bool drawer;

  /// 打开共享本机面板（抽屉底部入口），桌面侧栏不提供。
  final VoidCallback? onShareHost;

  const AppSidebar({
    super.key,
    required this.disks,
    required this.currentId,
    required this.onSelect,
    required this.onAddDisk,
    required this.onDeleteDisk,
    required this.onProbe,
    this.rail = false,
    this.drawer = false,
    this.onShareHost,
  });

  @override
  Widget build(BuildContext context) {
    final lanSharing = getIt<LanServer>().isRunning;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rail) _railHeader(context) else _wideHeader(context),
        if (!rail) ...[
          const SizedBox(height: AppDimens.sp3),
          const SectionLabel('我的盘'),
          const SizedBox(height: AppDimens.sp2),
        ] else
          const SizedBox(height: AppDimens.sp2),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              for (final d in disks)
                Padding(
                  padding: const EdgeInsets.only(bottom: AppDimens.sp2),
                  child: _DiskCard(
                    disk: d,
                    selected: d.id == currentId,
                    rail: rail,
                    lanSharing: lanSharing,
                    onSelect: () => onSelect(d.id),
                    onProbe: () => onProbe(d.id),
                    onDelete: d.isDefault ? null : () => onDeleteDisk(d),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppDimens.sp2),
        _footerButton(
          context,
          icon: Icons.add_rounded,
          label: '添加盘',
          accent: true,
          onTap: onAddDisk,
        ),
        if (drawer && onShareHost != null) ...[
          const SizedBox(height: AppDimens.sp2),
          _footerButton(
            context,
            icon: Icons.wifi_tethering,
            label: '共享本机…',
            onTap: onShareHost!,
          ),
        ],
        const SizedBox(height: AppDimens.sp2),
        _footerButton(
          context,
          icon: Icons.tune_rounded,
          label: '设置',
          onTap: () => showSettingsSheet(context),
        ),
      ],
    );
  }

  Widget _footerButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool accent = false,
  }) {
    return GlassPanel(
      radius: AppDimens.radiusSmall,
      level: GlassLevel.card,
      onTap: onTap,
      padding: EdgeInsets.symmetric(
        vertical: AppDimens.sp3,
        horizontal: rail ? AppDimens.sp2 : AppDimens.sp3,
      ),
      child: Row(
        mainAxisAlignment: rail
            ? MainAxisAlignment.center
            : MainAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 20,
            color: accent ? context.brandColor : context.mutedInkColor,
          ),
          if (!rail) ...[const SizedBox(width: AppDimens.sp2), Text(label)],
        ],
      ),
    );
  }

  Widget _wideHeader(BuildContext context) {
    return GlassPanel(
      radius: AppDimens.radiusPanel,
      level: GlassLevel.card,
      padding: const EdgeInsets.fromLTRB(
        AppDimens.sp3,
        AppDimens.sp3,
        AppDimens.sp3,
        AppDimens.sp3,
      ),
      child: Row(
        children: [
          _logo(context),
          const SizedBox(width: AppDimens.sp3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '闪传',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
                Text(
                  drawer ? '选择一个盘浏览' : '多源统一管理',
                  style: TextStyle(fontSize: 11, color: context.mutedInkColor),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _railHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppDimens.sp1),
      child: Center(child: _logo(context, size: 40)),
    );
  }

  Widget _logo(BuildContext context, {double size = 44}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [context.brandColor, AppColors.gold.withValues(alpha: .9)],
        ),
        borderRadius: BorderRadius.circular(size * 0.32),
        boxShadow: [
          BoxShadow(
            color: context.brandColor.withValues(alpha: .25),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Icon(
        Icons.swap_horiz_rounded,
        color: Colors.white,
        size: size * 0.5,
      ),
    );
  }
}

class _DiskCard extends StatefulWidget {
  final Disk disk;
  final bool selected;
  final bool rail;
  final bool lanSharing;
  final VoidCallback onSelect;
  final Future<void> Function() onProbe;
  final VoidCallback? onDelete;

  const _DiskCard({
    required this.disk,
    required this.selected,
    required this.rail,
    required this.lanSharing,
    required this.onSelect,
    required this.onProbe,
    required this.onDelete,
  });

  @override
  State<_DiskCard> createState() => _DiskCardState();
}

class _DiskCardState extends State<_DiskCard> {
  /// 离线盘点按后的 probe 期间为 true，副标题显示「重连中…」。
  bool _probing = false;

  Disk get disk => widget.disk;

  Future<void> _handleTap() async {
    if (disk.online) {
      widget.onSelect();
      return;
    }
    if (_probing) return;
    setState(() => _probing = true);
    try {
      await widget.onProbe();
    } finally {
      if (mounted) setState(() => _probing = false);
    }
  }

  String _subtitle() {
    if (_probing) return '重连中…';
    if (!disk.online) return '离线 · 轻点重连';
    switch (disk.type) {
      case DiskType.local:
        if (widget.lanSharing) return '本机 · 共享中 ↗';
        return '本机';
      case DiskType.oss:
        final bucket = disk.config['bucket'] as String? ?? '';
        return bucket.isEmpty ? '阿里云 OSS' : '阿里云 OSS · $bucket';
      case DiskType.lan:
        return '局域网 · 我连入 ↘';
      case DiskType.bluetooth:
        return '蓝牙通道 · 我连入 ↘';
    }
  }

  @override
  Widget build(BuildContext context) {
    final rail = widget.rail;
    final opacity = disk.online ? 1.0 : 0.62;
    Widget card = Opacity(
      opacity: opacity,
      child: GlassPanel(
        radius: AppDimens.radiusSmall,
        level: GlassLevel.card,
        selected: widget.selected && disk.online,
        onTap: _handleTap,
        padding: EdgeInsets.symmetric(
          horizontal: rail ? AppDimens.sp2 : AppDimens.sp2,
          vertical: rail ? AppDimens.sp2 : AppDimens.sp2,
        ),
        child: rail
            ? Column(
                children: [
                  DiskAvatar(type: disk.type, size: 28),
                  const SizedBox(height: AppDimens.sp1),
                  Text(
                    disk.nickname,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10),
                  ),
                  StatusDot(online: disk.online, size: 6),
                ],
              )
            : Row(
                children: [
                  DiskAvatar(type: disk.type, size: 36),
                  const SizedBox(width: AppDimens.sp3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          disk.nickname,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          _subtitle(),
                          style: TextStyle(
                            fontSize: 11,
                            color: context.mutedInkColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  StatusDot(online: disk.online),
                ],
              ),
      ),
    );

    if (widget.onDelete == null) return card;
    return GestureDetector(
      onLongPress: () => _showDeleteMenu(context),
      onSecondaryTap: () => _showDeleteMenu(context),
      child: card,
    );
  }

  void _showDeleteMenu(BuildContext context) {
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
                  leading: Icon(
                    Icons.delete_outline,
                    color: AppColors.cinnabar.withValues(alpha: .9),
                  ),
                  title: Text('移除「${disk.nickname}」'),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onDelete?.call();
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
