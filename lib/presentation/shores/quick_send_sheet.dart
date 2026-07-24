import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/di.dart';
import '../../data/disk/disk_registry.dart';
import '../../domain/disk/disk.dart';
import '../../domain/disk/file_entry.dart';
import '../settings/settings_cubit.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';
import '../widgets/disk_avatar.dart';

/// 快捷送面板（NEW_UI P2-5）。桌面 ⌘K / Ctrl+K，移动端 ⚡ 按钮。
/// 返回选中的目标盘 id（取消为 null），由调用方继续调 showSendToDialog（P0-6）。
Future<String?> showQuickSendSheet(
  BuildContext context, {
  required String srcDiskId,
  required List<FileEntry> entries,
}) {
  if (entries.isEmpty) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('请先在文件列表中选择要发送的项')));
    return Future.value();
  }
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _QuickSendSheet(srcDiskId: srcDiskId, entries: entries),
  );
}

class _QuickSendSheet extends StatefulWidget {
  final String srcDiskId;
  final List<FileEntry> entries;

  const _QuickSendSheet({required this.srcDiskId, required this.entries});

  @override
  State<_QuickSendSheet> createState() => _QuickSendSheetState();
}

class _QuickSendSheetState extends State<_QuickSendSheet> {
  final _registry = getIt<DiskRegistry>();
  String? _highlightId;

  @override
  void initState() {
    super.initState();
    final settings = context.read<SettingsCubit>().state;
    _highlightId = settings.lastQuickSendDiskId;
  }

  List<Disk> get _targets => _registry.disks
      .where((d) => d.id != widget.srcDiskId && d.online)
      .toList();

  String _summary() {
    if (widget.entries.length == 1) return widget.entries.first.name;
    final first = widget.entries.first.name;
    return '$first 等 ${widget.entries.length} 项';
  }

  static String _diskSubtitle(Disk d) {
    switch (d.type) {
      case DiskType.oss:
        return 'OSS · 计费下行';
      case DiskType.lan:
        return '局域网 · 免流量';
      case DiskType.bluetooth:
        return '蓝牙 · 建议 <50MB';
      case DiskType.local:
        return '本机';
    }
  }

  void _sendTo(String diskId) => Navigator.pop(context, diskId);

  void _sendToHighlighted() {
    final id = _highlightId ?? (_targets.isNotEmpty ? _targets.first.id : null);
    if (id == null) return;
    _sendTo(id);
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsCubit>().state;
    final lastId = settings.lastQuickSendDiskId;
    final lastCount = settings.lastQuickSendItemCount;
    String? lastLabel;
    if (lastId != null && lastCount > 0) {
      try {
        final name = _registry.disks.firstWhere((d) => d.id == lastId).nickname;
        lastLabel = '上次: $lastCount 项 → $name';
      } catch (_) {}
    }

    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): _sendToHighlighted,
      },
      child: AuroraBackground(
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
                Row(
                  children: [
                    Icon(Icons.bolt_rounded, color: context.brandColor),
                    const SizedBox(width: AppDimens.sp2),
                    Text('快捷送', style: Theme.of(context).textTheme.titleMedium),
                    const Spacer(),
                    Text(
                      '↵ 复制',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.mutedInkColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimens.sp2),
                Text(
                  _summary(),
                  style: TextStyle(fontSize: 13, color: context.mutedInkColor),
                ),
                if (lastLabel != null) ...[
                  const SizedBox(height: AppDimens.sp2),
                  Text(
                    lastLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: context.brandColor,
                    ),
                  ),
                ],
                const SizedBox(height: AppDimens.sp4),
                Text(
                  '送往这些盘',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: context.mutedInkColor,
                  ),
                ),
                const SizedBox(height: AppDimens.sp2),
                if (_targets.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(AppDimens.sp4),
                    child: Text('没有其它可用的在线盘', textAlign: TextAlign.center),
                  )
                else
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.4,
                    ),
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final d in _targets)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppDimens.sp2,
                            ),
                            child: GlassPanel(
                              radius: AppDimens.radiusSmall,
                              level: GlassLevel.card,
                              selected: d.id == _highlightId,
                              onTap: () => _sendTo(d.id),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppDimens.sp3,
                                vertical: AppDimens.sp3,
                              ),
                              child: Row(
                                children: [
                                  DiskAvatar(type: d.type, size: 32),
                                  const SizedBox(width: AppDimens.sp3),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          d.nickname,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          _diskSubtitle(d),
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: context.mutedInkColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (d.id == _highlightId)
                                    Text(
                                      '默认',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: context.brandColor,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        if (settings.recentSendTargets.isNotEmpty) ...[
                          const SizedBox(height: AppDimens.sp2),
                          Text(
                            '最近',
                            style: TextStyle(
                              fontSize: 11,
                              color: context.mutedInkColor,
                            ),
                          ),
                          const SizedBox(height: AppDimens.sp1),
                          for (final id in settings.recentSendTargets)
                            if (_registry.disks.any(
                              (d) =>
                                  d.id == id &&
                                  d.id != widget.srcDiskId &&
                                  d.online,
                            ))
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  _registry.disks
                                      .firstWhere((d) => d.id == id)
                                      .nickname,
                                  style: const TextStyle(fontSize: 13),
                                ),
                                onTap: () => _sendTo(id),
                              ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
