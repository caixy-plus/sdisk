import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/di.dart';
import '../../core/format.dart';
import '../../data/disk/disk_registry.dart';
import '../../domain/disk/disk.dart';
import '../../domain/disk/file_entry.dart';
import '../theme/dimens.dart';
import '../transfer/send_to.dart';
import '../widgets/disk_avatar.dart';
import '../widgets/file_placeholders.dart';
import '../widgets/file_type_icon.dart';
import 'file_list_cubit.dart';
import 'file_ops.dart';

/// 单栏文件浏览器（NEW_UI P1-2）：一行工具栏 + 扁平列表/网格。
/// 工具栏构成对齐设计稿：常驻搜索框 + 排序 + 列表/网格 + ⋯ 更多。
/// Compact 下面包屑上移 AppBar（见 AppShell._TopbarCrumbs），非 Compact 保留整行面包屑。
class FileBrowser extends StatelessWidget {
  final bool compact;
  final bool showPeerPaneOption;
  final VoidCallback? onOpenPeerPane;

  const FileBrowser({
    super.key,
    this.compact = false,
    this.showPeerPaneOption = false,
    this.onOpenPeerPane,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FileListCubit, FileListState>(
      builder: (context, state) {
        final cubit = context.read<FileListCubit>();
        return Column(
          children: [
            _Toolbar(state: state, cubit: cubit, compact: compact),
            const SizedBox(height: AppDimens.sp1),
            Expanded(child: _body(context, state, cubit)),
            if (state.isMultiSelect) ...[
              const SizedBox(height: AppDimens.sp2),
              _SelectionBar(
                state: state,
                cubit: cubit,
                showPeerPaneOption: showPeerPaneOption,
                onOpenPeerPane: onOpenPeerPane,
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _body(BuildContext context, FileListState state, FileListCubit cubit) {
    final registry = getIt<DiskRegistry>();
    final disk = registry.disks.firstWhere(
      (d) => d.id == state.diskId,
      orElse: () => registry.disks.first,
    );
    if (!disk.online) {
      return DiskOfflineView(
        disk: disk,
        compact: compact,
        onReconnect: () async {
          await registry.probe(state.diskId);
          if (context.mounted) cubit.refresh();
        },
      );
    }
    switch (state.status) {
      case FileListStatus.loading:
      case FileListStatus.initial:
        return const Center(child: CircularProgressIndicator());
      case FileListStatus.error:
        return _ErrorView(
          message: state.error ?? '出错了',
          onRetry: cubit.refresh,
        );
      case FileListStatus.ready:
        final items = state.visible;
        if (items.isEmpty) {
          return const FolderEmptyView();
        }
        return RefreshIndicator(
          onRefresh: cubit.refresh,
          child: state.viewMode == FileViewMode.grid
              ? _FileGrid(items: items, state: state, cubit: cubit)
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: AppDimens.sp1),
                  itemCount: items.length,
                  itemBuilder: (_, i) => _FileTile(
                    entry: items[i],
                    selected: state.selected.contains(items[i].path),
                    multiSelect: state.isMultiSelect,
                    onTap: () => state.isMultiSelect
                        ? cubit.toggleSelect(items[i].path)
                        : cubit.open(items[i]),
                    onLongPress: () => cubit.toggleSelect(items[i].path),
                  ),
                ),
        );
    }
  }
}

class _Toolbar extends StatefulWidget {
  final FileListState state;
  final FileListCubit cubit;
  final bool compact;

  const _Toolbar({
    required this.state,
    required this.cubit,
    this.compact = false,
  });

  @override
  State<_Toolbar> createState() => _ToolbarState();
}

class _ToolbarState extends State<_Toolbar> {
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Disk? get _disk {
    final registry = getIt<DiskRegistry>();
    try {
      return registry.disks.firstWhere((d) => d.id == widget.state.diskId);
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final tools = Row(
      children: [
        Expanded(child: _searchField(context)),
        const SizedBox(width: 6),
        _sortTool(context),
        const SizedBox(width: 6),
        _viewTool(context),
        const SizedBox(width: 6),
        _moreTool(context),
      ],
    );
    // Compact：面包屑已上移 AppBar，工具栏保持简洁一行。
    if (widget.compact) return tools;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Breadcrumb(disk: _disk, path: widget.state.path, cubit: widget.cubit),
        const SizedBox(height: AppDimens.sp1),
        tools,
      ],
    );
  }

  Widget _searchField(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide(color: scheme.outline.withValues(alpha: .75)),
    );
    return SizedBox(
      height: 30,
      child: TextField(
        controller: _searchCtrl,
        style: const TextStyle(fontSize: 12),
        decoration: InputDecoration(
          hintText: '搜索当前文件夹',
          hintStyle: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          isDense: true,
          filled: true,
          fillColor: Theme.of(context).cardColor,
          prefixIcon: const Icon(Icons.search, size: 16),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 30,
            minHeight: 30,
          ),
          contentPadding: EdgeInsets.zero,
          border: border,
          enabledBorder: border,
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: scheme.primary, width: 1.5),
          ),
        ),
        onChanged: widget.cubit.search,
      ),
    );
  }

  /// 设计稿 .tool 按钮外壳：30px 高、圆角 9、描边卡片底。
  Widget _toolShell({required Widget child, String? tooltip}) {
    final scheme = Theme.of(context).colorScheme;
    Widget box = Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: scheme.outline.withValues(alpha: .75)),
      ),
      alignment: Alignment.center,
      child: child,
    );
    if (tooltip != null) box = Tooltip(message: tooltip, child: box);
    return box;
  }

  Widget _sortTool(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = widget.state;
    PopupMenuItem<FileSort> item(String label, FileSort sort) {
      return PopupMenuItem<FileSort>(
        value: sort,
        child: Row(
          children: [
            SizedBox(
              width: 14,
              child: state.sort == sort
                  ? Icon(Icons.check, size: 14, color: scheme.primary)
                  : null,
            ),
            const SizedBox(width: 6),
            Text(label),
          ],
        ),
      );
    }

    return PopupMenuButton<FileSort>(
      tooltip: '排序',
      onSelected: widget.cubit.setSort,
      itemBuilder: (_) => [
        item('按名称', FileSort.name),
        item('按大小', FileSort.size),
        item('按时间', FileSort.mtime),
        PopupMenuItem<FileSort>(
          enabled: false,
          child: Text(
            // 重复点选当前排序方式即切换升/降序（FileListCubit.setSort）。
            state.ascending ? '当前：升序' : '当前：降序',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ),
      ],
      child: _toolShell(
        child: Text(
          '排序',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
      ),
    );
  }

  Widget _viewTool(BuildContext context) {
    final isGrid = widget.state.viewMode == FileViewMode.grid;
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: () => widget.cubit.setViewMode(
        isGrid ? FileViewMode.list : FileViewMode.grid,
      ),
      child: _toolShell(
        tooltip: isGrid ? '列表视图' : '网格视图',
        child: Icon(
          isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded,
          size: 16,
        ),
      ),
    );
  }

  Widget _moreTool(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = widget.state;
    final cubit = widget.cubit;
    return PopupMenuButton<String>(
      tooltip: '更多',
      onSelected: (v) {
        switch (v) {
          case 'hidden':
            cubit.toggleHidden();
          case 'folder':
            FileOps.newFolder(context, cubit);
          case 'refresh':
            cubit.refresh();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'hidden',
          child: Row(
            children: [
              SizedBox(
                width: 14,
                child: state.showHidden
                    ? Icon(Icons.check, size: 14, color: scheme.primary)
                    : null,
              ),
              const SizedBox(width: 6),
              Text(state.showHidden ? '隐藏隐藏文件' : '显示隐藏文件'),
            ],
          ),
        ),
        const PopupMenuItem(value: 'folder', child: Text('新建文件夹')),
        const PopupMenuItem(value: 'refresh', child: Text('刷新')),
      ],
      child: _toolShell(child: const Icon(Icons.more_horiz, size: 16)),
    );
  }
}

class _Breadcrumb extends StatelessWidget {
  final Disk? disk;
  final String path;
  final FileListCubit cubit;

  const _Breadcrumb({
    required this.disk,
    required this.path,
    required this.cubit,
  });

  List<String> get _segments {
    if (path == '/') return [];
    return path.split('/').where((s) => s.isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final segments = _segments;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded, size: 18),
            tooltip: '上一级',
            visualDensity: VisualDensity.compact,
            onPressed: path == '/' ? null : cubit.goUp,
          ),
          if (disk != null) ...[
            DiskAvatar(type: disk!.type, size: 22),
            const SizedBox(width: AppDimens.sp1),
            _crumb(
              context,
              disk!.nickname,
              onTap: () => cubit.navigateTo('/'),
              bold: segments.isEmpty,
            ),
          ],
          for (var i = 0; i < segments.length; i++) ...[
            Icon(Icons.chevron_right, size: 16, color: scheme.outline),
            _crumb(
              context,
              segments[i],
              onTap: () {
                final sub = '/${segments.sublist(0, i + 1).join('/')}';
                cubit.navigateTo(sub);
              },
              bold: i == segments.length - 1,
            ),
          ],
        ],
      ),
    );
  }

  Widget _crumb(
    BuildContext context,
    String label, {
    required VoidCallback onTap,
    bool bold = false,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppDimens.sp1),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimens.sp1,
          vertical: AppDimens.sp1,
        ),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}

class _FileGrid extends StatelessWidget {
  final List<FileEntry> items;
  final FileListState state;
  final FileListCubit cubit;

  const _FileGrid({
    required this.items,
    required this.state,
    required this.cubit,
  });

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.symmetric(vertical: AppDimens.sp1),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 104,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 1.1,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final entry = items[i];
        final selected = state.selected.contains(entry.path);
        return _FileGridTile(
          entry: entry,
          selected: selected,
          multiSelect: state.isMultiSelect,
          onTap: () => state.isMultiSelect
              ? cubit.toggleSelect(entry.path)
              : cubit.open(entry),
          onLongPress: () => cubit.toggleSelect(entry.path),
        );
      },
    );
  }
}

/// 网格卡片：扁平（同列表行选中语义），勾选框在左上，名称单行省略。
class _FileGridTile extends StatelessWidget {
  final FileEntry entry;
  final bool selected;
  final bool multiSelect;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _FileGridTile({
    required this.entry,
    required this.selected,
    required this.multiSelect,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(AppDimens.radiusRow),
        hoverColor: scheme.onSurface.withValues(alpha: .05),
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primary.withValues(alpha: isDark ? .10 : .07)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppDimens.radiusRow),
            border: Border.all(
              color: selected
                  ? scheme.primary.withValues(alpha: .85)
                  : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Stack(
            children: [
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FileTypeIcon(entry: entry, size: 40),
                    const SizedBox(height: 6),
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              if (multiSelect)
                Positioned(
                  top: 0,
                  left: 0,
                  child: _SelectCheckbox(selected: selected, size: 16),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 多选动作条：全胶囊（圆角 999、卡片底、橙边 1.5），文字按钮三件套。
class _SelectionBar extends StatelessWidget {
  final FileListState state;
  final FileListCubit cubit;
  final bool showPeerPaneOption;
  final VoidCallback? onOpenPeerPane;

  const _SelectionBar({
    required this.state,
    required this.cubit,
    this.showPeerPaneOption = false,
    this.onOpenPeerPane,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = state.selectedTotalBytes;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: scheme.primary.withValues(alpha: 0.55),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Text(
            '已选 ${state.selected.length} 项',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              total > 0 ? '合计 ${formatSize(total)}' : '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
          _pill(
            label: '取消',
            foreground: scheme.onSurfaceVariant,
            onPressed: cubit.clearSelection,
          ),
          const SizedBox(width: 6),
          _pill(
            label: '删除',
            foreground: scheme.error,
            background: scheme.error.withValues(alpha: 0.12),
            onPressed: () {
              final entries = state.entries
                  .where((e) => state.selected.contains(e.path))
                  .toList();
              FileOps.delete(context, cubit, entries);
            },
          ),
          const SizedBox(width: 6),
          _pill(
            label: '发送',
            foreground: scheme.onPrimary,
            background: scheme.primary,
            onPressed: () async {
              final entries = state.entries
                  .where((e) => state.selected.contains(e.path))
                  .toList();
              final outcome = await showSendToDialog(
                context,
                srcDiskId: state.diskId,
                entries: entries,
                showPeerPaneOption: showPeerPaneOption,
              );
              if (outcome.enqueued) cubit.clearSelection();
              if (outcome.openPeerPane) onOpenPeerPane?.call();
            },
          ),
        ],
      ),
    );
  }

  Widget _pill({
    required String label,
    required Color foreground,
    required VoidCallback onPressed,
    Color? background,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ),
      ),
    );
  }
}

/// 文件行：扁平静车行（设计稿 .file-row）。透明底、radiusRow 圆角、
/// hover/pressed 淡底，选中 = primary 1.5px 边 + 7% 填充（glass 选中语义）。
class _FileTile extends StatelessWidget {
  final FileEntry entry;
  final bool selected;
  final bool multiSelect;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _FileTile({
    required this.entry,
    required this.selected,
    required this.multiSelect,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(AppDimens.radiusRow),
        hoverColor: scheme.onSurface.withValues(alpha: .05),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primary.withValues(alpha: isDark ? .10 : .07)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppDimens.radiusRow),
            border: Border.all(
              color: selected
                  ? scheme.primary.withValues(alpha: .85)
                  : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Row(
            children: [
              if (multiSelect) ...[
                _SelectCheckbox(selected: selected),
                const SizedBox(width: 8),
              ],
              FileTypeIcon(entry: entry, size: 28),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _meta(entry),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (!entry.isDir) ...[
                const SizedBox(width: 8),
                Text(
                  formatSize(entry.size),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (!multiSelect) _RowMenu(entry: entry),
            ],
          ),
        ),
      ),
    );
  }

  String _meta(FileEntry entry) {
    if (entry.isDir) return '文件夹 · ${formatRelativeTime(entry.mtimeUtc)}';
    return '${formatSize(entry.size)} · ${formatRelativeTime(entry.mtimeUtc)}';
  }
}

class _SelectCheckbox extends StatelessWidget {
  final bool selected;
  final double size;

  const _SelectCheckbox({required this.selected, this.size = 18});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? scheme.primary : Colors.transparent,
        border: Border.all(
          color: selected ? scheme.primary : scheme.outline,
          width: 1.5,
        ),
      ),
      child: selected
          ? Icon(Icons.check, size: size - 6, color: Colors.white)
          : null,
    );
  }
}

class _RowMenu extends StatelessWidget {
  final FileEntry entry;
  const _RowMenu({required this.entry});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<FileListCubit>();
    return SizedBox(
      width: 28,
      height: 32,
      child: PopupMenuButton<String>(
        icon: const Icon(Icons.more_vert, size: 20),
        iconSize: 20,
        padding: EdgeInsets.zero,
        tooltip: '更多',
        onSelected: (v) {
          switch (v) {
            case 'send':
              showSendToDialog(
                context,
                srcDiskId: cubit.state.diskId,
                entries: [entry],
              );
            case 'rename':
              FileOps.rename(context, cubit, entry);
            case 'delete':
              FileOps.delete(context, cubit, [entry]);
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'send',
            child: ListTile(
              dense: true,
              leading: Icon(Icons.send_rounded, size: 18),
              title: Text('发送到…'),
            ),
          ),
          PopupMenuItem(
            value: 'rename',
            enabled: cubit.canRename(entry),
            child: const ListTile(
              dense: true,
              leading: Icon(Icons.drive_file_rename_outline, size: 18),
              title: Text('重命名'),
            ),
          ),
          const PopupMenuItem(
            value: 'delete',
            child: ListTile(
              dense: true,
              leading: Icon(
                Icons.delete_outline,
                size: 18,
                color: Colors.redAccent,
              ),
              title: Text('删除'),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, size: 40),
          const SizedBox(height: AppDimens.sp3),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: AppDimens.sp3),
          FilledButton.tonal(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}
