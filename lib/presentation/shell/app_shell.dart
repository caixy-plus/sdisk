import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:path/path.dart' as p;

import '../../core/di.dart';
import '../../data/disk/disk_registry.dart';
import '../../data/lan/lan_join_event.dart';
import '../../data/lan/lan_server.dart';
import '../../domain/disk/disk.dart';
import '../../data/stats/transfer_stats_store.dart';
import '../../domain/settings/home_layout_mode.dart';
import '../../domain/transfer/transfer_manager.dart';
import '../settings/settings_cubit.dart';
import '../shores/shores_page.dart';
import '../disk/add_cloud_disk_sheet.dart';
import '../disk/add_bluetooth_disk_sheet.dart';
import '../disk/add_lan_disk_sheet.dart';
import '../disk/share_host_sheet.dart';
import '../file_list/dual_pane.dart';
import '../file_list/file_browser.dart';
import '../file_list/file_list_cubit.dart';
import '../shell/app_sidebar.dart';
import '../theme/dimens.dart';
import '../theme/glass.dart';
import '../widgets/disk_avatar.dart';
import '../widgets/file_placeholders.dart';
import '../widgets/status_dot.dart';
import '../transfer/transfer_cubit.dart';
import '../transfer/transfer_sheet.dart';

/// 应用外壳：三断点响应式布局（DESIGN §5.1）。
/// Compact(<600) 抽屉侧栏 / Medium(600-1024) 可折叠 / Expanded(>1024) 固定 300。
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final DiskRegistry _registry = getIt<DiskRegistry>();
  final LanServer _lanServer = getIt<LanServer>();
  late FileListCubit _fileCubit;
  late String _currentDiskId;
  StreamSubscription<LanJoinEvent>? _lanJoinSub;
  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();
  bool _hintDismissed = false;
  bool _peerSplitOpen = false;
  String? _peerDiskId;

  @override
  void initState() {
    super.initState();
    _currentDiskId = _registry.disks.first.id;
    _fileCubit = FileListCubit(_registry, _currentDiskId);
    _lanJoinSub = _lanServer.joinStream.listen(_onLanClientJoined);
  }

  void _onLanClientJoined(LanJoinEvent event) {
    _scaffoldMessengerKey.currentState?.showSnackBar(
      SnackBar(
        content: Text('有设备已接入共享：${event.clientHost}'),
        action: SnackBarAction(label: '知道了', onPressed: () {}),
        duration: const Duration(seconds: 5),
      ),
    );
  }

  @override
  void dispose() {
    _lanJoinSub?.cancel();
    _fileCubit.close();
    super.dispose();
  }

  void _switchDisk(String diskId) {
    setState(() => _currentDiskId = diskId);
    _fileCubit.switchDisk(diskId);
    Navigator.of(context).maybePop(); // 关闭抽屉（Compact）
  }

  /// 添加盘 / 共享本机入口。蓝牙后续里程碑接入。
  Future<void> _addDisk() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => AuroraBackground(
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.storage_rounded),
                title: const Text('本地文件夹'),
                subtitle: const Text('把一个文件夹作为盘'),
                onTap: () => Navigator.pop(ctx, 'local'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.cloud_rounded,
                  color: Colors.blueAccent,
                ),
                title: const Text('阿里云 OSS'),
                subtitle: const Text('用 AccessKey 直连 Bucket'),
                onTap: () => Navigator.pop(ctx, 'oss'),
              ),
              ListTile(
                leading: const Icon(Icons.lan_rounded, color: Colors.teal),
                title: const Text('局域网共享'),
                subtitle: const Text('发现同一 Wi-Fi 下的共享设备'),
                onTap: () => Navigator.pop(ctx, 'lan'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.bluetooth_rounded,
                  color: Colors.deepPurple,
                ),
                title: const Text('蓝牙通道'),
                subtitle: const Text('无网小文件，建议 <50MB'),
                onTap: () => Navigator.pop(ctx, 'bluetooth'),
              ),
              ListTile(
                leading: const Icon(Icons.wifi_tethering),
                title: const Text('共享本机…'),
                subtitle: const Text('把本机文件夹开放给其它设备'),
                onTap: () => Navigator.pop(ctx, 'share'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (action == null || !mounted) return;

    switch (action) {
      case 'local':
        final dir = await FilePicker.getDirectoryPath(
          dialogTitle: '选择要作为盘的文件夹',
        );
        if (dir == null) return;
        _registry.addLocalDisk(p.basename(dir), dir);
        if (mounted) setState(() {});
        break;
      case 'oss':
        final added = await showAddCloudDiskSheet(context);
        if (added == true && mounted) setState(() {});
        break;
      case 'lan':
        final added = await showAddLanDiskSheet(context);
        if (added == true && mounted) setState(() {});
        break;
      case 'bluetooth':
        final added = await showAddBluetoothDiskSheet(context);
        if (added == true && mounted) setState(() {});
        break;
      case 'share':
        await _shareHost();
        break;
    }
  }

  /// 共享本机面板（抽屉底部入口与添加盘菜单共用）。
  Future<void> _shareHost() async {
    await showShareHostSheet(context);
    if (mounted) setState(() {});
  }

  Future<void> _deleteDisk(Disk disk) async {
    if (disk.isDefault) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移除盘配置？'),
        content: Text(
          '将从 SDisk 中移除「${disk.nickname}」的配置。'
          '${disk.type == DiskType.oss ? '\n对应 AccessKey 凭证也会从安全存储中删除。' : ''}'
          '\n不会删除盘中的文件。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _registry.remove(disk.id);
    if (!mounted) return;
    await context.read<SettingsCubit>().clearShoreDiskId(disk.id);
    if (_currentDiskId == disk.id) {
      _currentDiskId = _registry.disks.first.id;
      _fileCubit.switchDisk(_currentDiskId);
    }
    if (mounted) setState(() {});
  }

  Future<void> _probeDisk(String diskId) async {
    await _registry.probe(diskId);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider<TransferCubit>(
      create: (_) =>
          TransferCubit(getIt<TransferManager>(), getIt<TransferStatsStore>()),
      child: BlocProvider.value(
        value: _fileCubit,
        child: ScaffoldMessenger(
          key: _scaffoldMessengerKey,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final w = constraints.maxWidth;
              if (w < 600) return _compact();
              if (w < 1024) return _medium(rail: true);
              return _wide();
            },
          ),
        ),
      ),
    );
  }

  /// 宽屏：经典侧栏双栏 或 两岸·传输河。
  Widget _wide() {
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, settings) {
        if (settings.homeLayout == HomeLayoutMode.shores) {
          return AuroraBackground(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: SafeArea(child: ShoresPage(onAddDisk: _addDisk)),
            ),
          );
        }
        return _medium(rail: false);
      },
    );
  }

  // Compact：侧栏作为抽屉，或两岸竖屏布局
  Widget _compact() {
    return BlocBuilder<SettingsCubit, SettingsState>(
      builder: (context, settings) {
        if (settings.homeLayout == HomeLayoutMode.shores) {
          return _compactShores();
        }
        return _compactClassic();
      },
    );
  }

  Widget _compactShores() {
    return AuroraBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: const Text('两岸互传'),
          actions: [_transferAction(context)],
        ),
        drawer: Drawer(
          width: 280,
          backgroundColor: Colors.transparent,
          child: AuroraBackground(
            child: SafeArea(
              child: AppSidebar(
                disks: _registry.disks,
                currentId: _currentDiskId,
                onSelect: _switchDisk,
                onAddDisk: _addDisk,
                onDeleteDisk: _deleteDisk,
                onProbe: _probeDisk,
                drawer: true,
                onShareHost: _shareHost,
              ),
            ),
          ),
        ),
        body: SafeArea(child: ShoresPage(onAddDisk: _addDisk, compact: true)),
      ),
    );
  }

  Widget _compactClassic() {
    final dualAvailable = _registry.disks.length >= 2;
    final landscape =
        MediaQuery.orientationOf(context) == Orientation.landscape;
    final showDual = dualAvailable && (landscape || _peerSplitOpen);
    final peerId = _peerDiskId ?? _otherDiskId;
    final scheme = Theme.of(context).colorScheme;

    return AuroraBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          toolbarHeight: 44,
          titleSpacing: 0,
          title: showDual
              ? Text(
                  landscape ? '左右互传' : '上下互传',
                  style: Theme.of(
                    context,
                  ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _currentDisk.nickname,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    _TopbarCrumbs(disk: _currentDisk),
                  ],
                ),
          actions: [
            if (dualAvailable && !landscape)
              IconButton(
                style: showDual
                    ? IconButton.styleFrom(
                        foregroundColor: scheme.primary,
                        backgroundColor: scheme.primary.withValues(alpha: 0.12),
                      )
                    : null,
                icon: Icon(
                  showDual
                      ? Icons.close_fullscreen
                      : Icons.view_agenda_outlined,
                  size: 20,
                ),
                tooltip: showDual ? '收起对面栏' : '展开对面栏',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _peerSplitOpen = !showDual),
              ),
            _transferAction(context),
          ],
        ),
        drawer: Drawer(
          width: 280,
          backgroundColor: Colors.transparent,
          child: AuroraBackground(
            child: SafeArea(
              child: AppSidebar(
                disks: _registry.disks,
                currentId: _currentDiskId,
                onSelect: _switchDisk,
                onAddDisk: _addDisk,
                onDeleteDisk: _deleteDisk,
                onProbe: _probeDisk,
                drawer: true,
                onShareHost: _shareHost,
              ),
            ),
          ),
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppDimens.sp2,
              AppDimens.sp1,
              AppDimens.sp2,
              AppDimens.sp2,
            ),
            child: Column(
              children: [
                if (!showDual) ...[
                  _DiskChipRow(
                    disks: _registry.disks,
                    currentId: _currentDiskId,
                    onSelect: _switchDisk,
                    onProbe: _probeDisk,
                  ),
                  const SizedBox(height: AppDimens.sp1),
                ],
                if (_showAddDiskHint) ...[
                  AddDiskHintBanner(
                    onAddDisk: _addDisk,
                    onDismiss: () => setState(() => _hintDismissed = true),
                  ),
                  const SizedBox(height: AppDimens.sp2),
                ],
                Expanded(
                  child: showDual
                      ? DualPane(
                          leftDiskId: _currentDiskId,
                          rightDiskId: peerId,
                          axis: landscape ? Axis.horizontal : Axis.vertical,
                          onCollapse: () =>
                              setState(() => _peerSplitOpen = false),
                        )
                      : FileBrowser(
                          compact: true,
                          showPeerPaneOption: dualAvailable,
                          onOpenPeerPane: () =>
                              setState(() => _peerSplitOpen = true),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Medium/Expanded：侧栏固定（rail=true 为窄栏，false 为宽栏）
  Widget _medium({required bool rail}) {
    return AuroraBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Row(
            children: [
              SizedBox(
                width: rail ? 84 : 240,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: AppSidebar(
                    disks: _registry.disks,
                    currentId: _currentDiskId,
                    onSelect: _switchDisk,
                    onAddDisk: _addDisk,
                    onDeleteDisk: _deleteDisk,
                    onProbe: _probeDisk,
                    rail: rail,
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              rail ? _currentDisk.nickname : '分栏互传',
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                          ),
                          _transferAction(context),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (rail) ...[
                        _DiskChipRow(
                          disks: _registry.disks,
                          currentId: _currentDiskId,
                          onSelect: _switchDisk,
                          onProbe: _probeDisk,
                        ),
                        const SizedBox(height: AppDimens.sp1),
                      ],
                      // Medium(rail) 单栏；Expanded 双栏拖拽互传（DESIGN §5.1/§5.4）
                      Expanded(
                        child: rail
                            ? const FileBrowser()
                            : DualPane(
                                leftDiskId: _currentDiskId,
                                rightDiskId: _otherDiskId,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Disk get _currentDisk =>
      _registry.disks.firstWhere((d) => d.id == _currentDiskId);

  bool get _showAddDiskHint =>
      !_hintDismissed &&
      _registry.disks.length == 1 &&
      _registry.disks.first.type == DiskType.local;

  /// 双栏右侧默认盘：取第一个不同于当前的盘，否则同盘。
  String get _otherDiskId {
    final other = _registry.disks.firstWhere(
      (d) => d.id != _currentDiskId,
      orElse: () => _currentDisk,
    );
    return other.id;
  }

  Widget _transferAction(BuildContext context) {
    return BlocBuilder<TransferCubit, dynamic>(
      builder: (context, _) {
        final count = context.read<TransferCubit>().activeCount;
        return Stack(
          alignment: Alignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.swap_vert_rounded, size: 20),
              tooltip: '传输',
              visualDensity: VisualDensity.compact,
              onPressed: () => showTransferSheet(context),
            ),
            if (count > 0)
              Positioned(
                right: 6,
                top: 6,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(fontSize: 9, color: Colors.white),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// 盘芯片行（设计稿 .disk-chip-row）：Compact / Medium(rail) 断点下
/// AppBar 之下、工具栏之上的横向滑动切盘条。
/// 在线盘点按切盘（同侧栏选盘），离线盘点按走 probe 重连（同侧栏入口）。
/// 借助 FileListCubit 状态流刷新：切盘 / 重连后 refresh 都会触发重建。
class _DiskChipRow extends StatelessWidget {
  final List<Disk> disks;
  final String currentId;
  final void Function(String diskId) onSelect;
  final Future<void> Function(String diskId) onProbe;

  const _DiskChipRow({
    required this.disks,
    required this.currentId,
    required this.onSelect,
    required this.onProbe,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FileListCubit, FileListState>(
      builder: (context, _) {
        return SizedBox(
          height: 34,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(top: 6),
            itemCount: disks.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) => _chip(context, disks[i]),
          ),
        );
      },
    );
  }

  Widget _chip(BuildContext context, Disk disk) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final active = disk.id == currentId;
    return Opacity(
      opacity: disk.online ? 1 : 0.62,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => disk.online ? onSelect(disk.id) : onProbe(disk.id),
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
            decoration: BoxDecoration(
              color: active
                  ? scheme.primary.withValues(alpha: isDark ? 0.14 : 0.10)
                  : Theme.of(context).cardColor,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: active
                    ? scheme.primary.withValues(alpha: 0.55)
                    : scheme.outline.withValues(alpha: 0.75),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DiskAvatar(type: disk.type, size: 18),
                const SizedBox(width: 6),
                Text(
                  disk.nickname,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 6),
                StatusDot(online: disk.online, size: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact AppBar 副标题：可点击分段面包屑（设计稿 .crumbs）。
/// 盘名 › 段1 › 段2；当前段加粗不可点，其余段点按跳转对应目录。
class _TopbarCrumbs extends StatelessWidget {
  final Disk disk;

  const _TopbarCrumbs({required this.disk});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FileListCubit, FileListState>(
      builder: (context, state) {
        final cubit = context.read<FileListCubit>();
        final scheme = Theme.of(context).colorScheme;
        final segments = state.path
            .split('/')
            .where((s) => s.isNotEmpty)
            .toList();
        final crumbs = <Widget>[
          _crumb(
            context,
            disk.nickname,
            bold: segments.isEmpty,
            onTap: segments.isEmpty ? null : () => cubit.navigateTo('/'),
          ),
        ];
        for (var i = 0; i < segments.length; i++) {
          crumbs.add(
            Text(
              ' › ',
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          );
          final sub = '/${segments.sublist(0, i + 1).join('/')}';
          final isLast = i == segments.length - 1;
          crumbs.add(
            _crumb(
              context,
              segments[i],
              bold: isLast,
              onTap: isLast ? null : () => cubit.navigateTo(sub),
            ),
          );
        }
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: crumbs),
        );
      },
    );
  }

  Widget _crumb(
    BuildContext context,
    String label, {
    required bool bold,
    VoidCallback? onTap,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final text = Text(
      label,
      style: TextStyle(
        fontSize: 11,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        color: bold ? scheme.onSurface : scheme.onSurfaceVariant,
      ),
    );
    if (onTap == null) return text;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1),
        child: text,
      ),
    );
  }
}
