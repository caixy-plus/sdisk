import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/di.dart';
import '../../core/format.dart';
import '../../data/disk/disk_registry.dart';
import '../../domain/disk/disk.dart';
import '../../domain/transfer/transfer_task.dart';
import '../settings/settings_cubit.dart';
import '../file_list/disk_pane.dart';
import '../file_list/file_list_cubit.dart';
import '../theme/dimens.dart';
import '../theme/app_theme.dart';
import '../transfer/send_to.dart';
import '../transfer/transfer_cubit.dart';
import 'disk_dock.dart';
import 'quick_send_sheet.dart';
import 'transfer_dock.dart';
import 'transfer_river.dart';

/// 两岸 · 传输河首页（NEW_UI P2-2 / P2-6）。
class ShoresPage extends StatefulWidget {
  final VoidCallback onAddDisk;
  final bool compact;

  const ShoresPage({super.key, required this.onAddDisk, this.compact = false});

  @override
  State<ShoresPage> createState() => _ShoresPageState();
}

class _ShoresPageState extends State<ShoresPage> {
  final DiskRegistry _registry = getIt<DiskRegistry>();
  late FileListCubit _leftCubit;
  late FileListCubit _rightCubit;
  late String _leftId;
  late String _rightId;

  @override
  void initState() {
    super.initState();
    _initShores();
  }

  void _initShores() {
    final settings = context.read<SettingsCubit>().state;
    final (left, right) = _resolveShores(
      settings.leftShoreDiskId,
      settings.rightShoreDiskId,
    );
    _leftId = left;
    _rightId = right;
    _leftCubit = FileListCubit(_registry, _leftId);
    _rightCubit = FileListCubit(_registry, _rightId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final s = context.read<SettingsCubit>().state;
      if (s.leftShoreDiskId != _leftId || s.rightShoreDiskId != _rightId) {
        context.read<SettingsCubit>().setShoreDiskIds(
          leftShoreDiskId: _leftId,
          rightShoreDiskId: _rightId,
        );
      }
    });
  }

  /// 解析岸盘 id：持久化 id 不存在或与另一岸冲突时回退到可用盘
  /// （online 优先），保证两岸始终指向有效盘（R18）。
  (String, String) _resolveShores(String? left, String? right) {
    final disks = _registry.disks;
    String pick(String? id, {String? exclude}) {
      if (id != null && id != exclude && disks.any((d) => d.id == id)) {
        return id;
      }
      final candidates = disks.where((d) => d.id != exclude).toList();
      final pool = candidates.isEmpty ? disks : candidates;
      return pool.firstWhere((d) => d.online, orElse: () => pool.first).id;
    }

    final l = pick(left);
    return (l, pick(right, exclude: l));
  }

  @override
  void dispose() {
    _leftCubit.close();
    _rightCubit.close();
    super.dispose();
  }

  void _applyShoreIds(String left, String right) {
    if (left == _leftId && right == _rightId) return;
    setState(() {
      _leftId = left;
      _rightId = right;
      _leftCubit.switchDisk(left);
      _rightCubit.switchDisk(right);
    });
  }

  void _onRiverDrop(DragPayload payload) {
    final srcLeft = payload.srcDiskId == _leftId;
    final dstId = srcLeft ? _rightId : _leftId;
    final dstDir = srcLeft ? _rightCubit.state.path : _leftCubit.state.path;
    showSendToDialog(
      context,
      srcDiskId: payload.srcDiskId,
      entries: payload.entries,
      dstBaseDir: dstDir,
      fixedDstDiskId: dstId,
    );
  }

  Future<void> _sendSelectionToOpposite({
    required FileListCubit from,
    required String toDiskId,
    required String toDir,
  }) async {
    final state = from.state;
    if (state.selected.isEmpty) return;
    final entries = state.entries
        .where((e) => state.selected.contains(e.path))
        .toList();
    final ok = await showSendToDialog(
      context,
      srcDiskId: state.diskId,
      entries: entries,
      dstBaseDir: toDir,
      fixedDstDiskId: toDiskId,
    );
    if (ok.enqueued) from.clearSelection();
  }

  Future<void> _openQuickSend() async {
    FileListCubit from;
    String dstDir;
    if (_leftCubit.state.selected.isNotEmpty) {
      from = _leftCubit;
      dstDir = _rightCubit.state.path;
    } else if (_rightCubit.state.selected.isNotEmpty) {
      from = _rightCubit;
      dstDir = _leftCubit.state.path;
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请先在左岸或右岸选择要发送的文件')));
      return;
    }
    final state = from.state;
    final entries = state.entries
        .where((e) => state.selected.contains(e.path))
        .toList();
    final diskId = await showQuickSendSheet(
      context,
      srcDiskId: state.diskId,
      entries: entries,
    );
    if (diskId == null || !mounted) return;
    await showSendToDialog(
      context,
      srcDiskId: state.diskId,
      entries: entries,
      dstBaseDir: dstDir,
      fixedDstDiskId: diskId,
    );
  }

  List<TransferTask> _ghostTasks(String dstDiskId, String dir) {
    return context.read<TransferCubit>().state.where((t) {
      if (t.dstDiskId != dstDiskId) return false;
      if (t.state != TransferState.running && t.state != TransferState.queued) {
        return false;
      }
      if (t.items.isEmpty) return false;
      final parent = _parentDir(t.items.first.dstPath);
      return parent == dir || dir == '/' && parent == '/';
    }).toList();
  }

  String _parentDir(String path) {
    if (path == '/') return '/';
    final i = path.lastIndexOf('/');
    return i <= 0 ? '/' : path.substring(0, i);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
            _openQuickSend,
        const SingleActivator(LogicalKeyboardKey.keyK, control: true):
            _openQuickSend,
      },
      child: Focus(
        autofocus: !widget.compact,
        child: BlocListener<SettingsCubit, SettingsState>(
          listenWhen: (a, b) =>
              a.leftShoreDiskId != b.leftShoreDiskId ||
              a.rightShoreDiskId != b.rightShoreDiskId,
          listener: (context, state) {
            final (left, right) = _resolveShores(
              state.leftShoreDiskId,
              state.rightShoreDiskId,
            );
            if (state.leftShoreDiskId != left ||
                state.rightShoreDiskId != right) {
              context.read<SettingsCubit>().setShoreDiskIds(
                leftShoreDiskId: left,
                rightShoreDiskId: right,
              );
            }
            _applyShoreIds(left, right);
          },
          child: Padding(
            padding: const EdgeInsets.all(AppDimens.sp3),
            child: widget.compact ? _buildCompact() : _buildDesktop(),
          ),
        ),
      ),
    );
  }

  Widget _buildDesktop() {
    return Column(
      children: [
        DiskDock(
          leftDiskId: _leftId,
          rightDiskId: _rightId,
          onAddDisk: widget.onAddDisk,
          onQuickSend: _openQuickSend,
        ),
        const SizedBox(height: AppDimens.sp3),
        Expanded(child: _desktopShores()),
        const SizedBox(height: AppDimens.sp2),
        _bottomInfo(context),
        const SizedBox(height: AppDimens.sp2),
        const TransferDock(),
      ],
    );
  }

  Widget _buildCompact() {
    return Column(
      children: [
        DiskDock(
          leftDiskId: _leftId,
          rightDiskId: _rightId,
          onAddDisk: widget.onAddDisk,
          onQuickSend: _openQuickSend,
        ),
        const SizedBox(height: AppDimens.sp2),
        Expanded(
          flex: 5,
          child: BlocBuilder<FileListCubit, FileListState>(
            bloc: _leftCubit,
            builder: (context, _) => _shorePane(isLeft: true),
          ),
        ),
        const SizedBox(height: AppDimens.sp2),
        BlocBuilder<TransferCubit, List<TransferTask>>(
          builder: (context, tasks) {
            final inFlight = tasks.where((t) => t.isActive).length;
            return TransferRiver(
              leftDiskId: _leftId,
              rightDiskId: _rightId,
              leftPath: _leftCubit.state.path,
              rightPath: _rightCubit.state.path,
              inFlightCount: inFlight,
              onDrop: _onRiverDrop,
              axis: Axis.horizontal,
            );
          },
        ),
        const SizedBox(height: AppDimens.sp2),
        Expanded(
          flex: 5,
          child: BlocBuilder<FileListCubit, FileListState>(
            bloc: _rightCubit,
            builder: (context, _) => _shorePane(isLeft: false),
          ),
        ),
        const SizedBox(height: AppDimens.sp2),
        _bottomInfo(context),
        const SizedBox(height: AppDimens.sp2),
        const TransferDock(compact: true),
      ],
    );
  }

  Widget _desktopShores() {
    return BlocBuilder<TransferCubit, List<TransferTask>>(
      builder: (context, tasks) {
        final inFlight = tasks.where((t) => t.isActive).length;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: BlocBuilder<FileListCubit, FileListState>(
                bloc: _leftCubit,
                builder: (context, leftState) => _shorePane(isLeft: true),
              ),
            ),
            const SizedBox(width: AppDimens.sp2),
            TransferRiver(
              leftDiskId: _leftId,
              rightDiskId: _rightId,
              leftPath: _leftCubit.state.path,
              rightPath: _rightCubit.state.path,
              inFlightCount: inFlight,
              onDrop: _onRiverDrop,
            ),
            const SizedBox(width: AppDimens.sp2),
            Expanded(
              child: BlocBuilder<FileListCubit, FileListState>(
                bloc: _rightCubit,
                builder: (context, rightState) => _shorePane(isLeft: false),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _shorePane({required bool isLeft}) {
    final cubit = isLeft ? _leftCubit : _rightCubit;
    final diskId = isLeft ? _leftId : _rightId;
    final otherId = isLeft ? _rightId : _leftId;
    final otherCubit = isLeft ? _rightCubit : _leftCubit;
    final header = isLeft ? '↑ 左岸 · 源' : '↓ 右岸 · 目标';
    final ghosts = isLeft
        ? const <TransferTask>[]
        : _ghostTasks(diskId, cubit.state.path);

    return Column(
      children: [
        Expanded(
          child: DiskPane(
            key: ValueKey('shore-$diskId'),
            diskId: diskId,
            cubit: cubit,
            showDiskSelector: false,
            shoreHeader: header,
            showOssHint: false,
            ghostTasks: ghosts,
          ),
        ),
        const SizedBox(height: AppDimens.sp2),
        BlocBuilder<FileListCubit, FileListState>(
          bloc: cubit,
          builder: (context, state) {
            if (!state.isMultiSelect) return const SizedBox.shrink();
            final bytes = state.selectedTotalBytes;
            final sizeLabel = bytes > 0 ? ' · ${formatSize(bytes)}' : '';
            return Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimens.sp3,
                vertical: AppDimens.sp2,
              ),
              decoration: BoxDecoration(
                color: context.brandColor.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(AppDimens.radiusPanel),
                border: Border.all(
                  color: context.brandColor.withValues(alpha: 0.8),
                  width: 1.5,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text('已选 ${state.selected.length} 项$sizeLabel'),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _sendSelectionToOpposite(
                      from: cubit,
                      toDiskId: otherId,
                      toDir: otherCubit.state.path,
                    ),
                    child: const Text('拖入河中 →'),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _bottomInfo(BuildContext context) {
    final rightDisk = _registry.disks.firstWhere(
      (d) => d.id == _rightId,
      orElse: () => _registry.disks.first,
    );
    if (rightDisk.type != DiskType.oss) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.sp3,
        vertical: AppDimens.sp2,
      ),
      decoration: BoxDecoration(
        color: AppColors.ossBlue.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
      ),
      child: Text(
        'OSS 下行计费 · 复制默认，不删源',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11, color: context.mutedInkColor),
      ),
    );
  }
}
