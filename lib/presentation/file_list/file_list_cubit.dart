import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/disk/disk_registry.dart';
import '../../domain/disk/file_entry.dart';

enum FileSort { name, size, mtime, type }

enum FileViewMode { list, grid }

enum FileListStatus { initial, loading, ready, error }

class FileListState extends Equatable {
  final String diskId;
  final String path;
  final FileListStatus status;
  final List<FileEntry> entries;
  final FileSort sort;
  final bool ascending;
  final String query;
  final String? error;
  final Set<String> selected;
  final bool showHidden;
  final FileViewMode viewMode;

  const FileListState({
    required this.diskId,
    this.path = '/',
    this.status = FileListStatus.initial,
    this.entries = const [],
    this.sort = FileSort.name,
    this.ascending = true,
    this.query = '',
    this.error,
    this.selected = const {},
    this.showHidden = false,
    this.viewMode = FileViewMode.list,
  });

  bool get isMultiSelect => selected.isNotEmpty;

  int get selectedTotalBytes => entries
      .where((e) => selected.contains(e.path) && !e.isDir)
      .fold<int>(0, (sum, e) => sum + (e.size ?? 0));

  List<FileEntry> get visible {
    final q = query.trim().toLowerCase();
    var list = entries
        .where((e) => showHidden || !e.name.startsWith('.'))
        .toList();
    if (q.isNotEmpty) {
      list = list.where((e) => e.name.toLowerCase().contains(q)).toList();
    }
    list = [...list]..sort(_compare);
    return list;
  }

  int _compare(FileEntry a, FileEntry b) {
    if (a.isDir != b.isDir) return a.isDir ? -1 : 1; // 目录恒在前
    int r;
    switch (sort) {
      case FileSort.name:
        r = a.name.toLowerCase().compareTo(b.name.toLowerCase());
        break;
      case FileSort.size:
        r = (a.size ?? 0).compareTo(b.size ?? 0);
        break;
      case FileSort.mtime:
        r = (a.mtimeUtc ?? DateTime(0)).compareTo(b.mtimeUtc ?? DateTime(0));
        break;
      case FileSort.type:
        r = _ext(a.name).compareTo(_ext(b.name));
        break;
    }
    return ascending ? r : -r;
  }

  String _ext(String name) {
    final i = name.lastIndexOf('.');
    return i < 0 ? '' : name.substring(i + 1).toLowerCase();
  }

  FileListState copyWith({
    String? diskId,
    String? path,
    FileListStatus? status,
    List<FileEntry>? entries,
    FileSort? sort,
    bool? ascending,
    String? query,
    String? error,
    Set<String>? selected,
    bool? showHidden,
    FileViewMode? viewMode,
  }) {
    return FileListState(
      diskId: diskId ?? this.diskId,
      path: path ?? this.path,
      status: status ?? this.status,
      entries: entries ?? this.entries,
      sort: sort ?? this.sort,
      ascending: ascending ?? this.ascending,
      query: query ?? this.query,
      error: error,
      selected: selected ?? this.selected,
      showHidden: showHidden ?? this.showHidden,
      viewMode: viewMode ?? this.viewMode,
    );
  }

  @override
  List<Object?> get props => [
    diskId,
    path,
    status,
    entries,
    sort,
    ascending,
    query,
    error,
    selected,
    showHidden,
    viewMode,
  ];
}

/// 文件列表 / 路径导航 / 排序搜索 / 多选（DESIGN §8.4）。
class FileListCubit extends Cubit<FileListState> {
  final DiskRegistry _registry;
  int _loadGeneration = 0;

  FileListCubit(this._registry, String diskId)
    : super(FileListState(diskId: diskId)) {
    load('/');
  }

  Future<void> load(String path) async {
    final generation = ++_loadGeneration;
    final diskId = state.diskId;
    emit(
      state.copyWith(status: FileListStatus.loading, path: path, selected: {}),
    );
    final repo = _registry.repoFor(diskId);
    if (repo == null) {
      emit(state.copyWith(status: FileListStatus.error, error: '盘不可用'));
      return;
    }
    try {
      // 聚合全部分页：OSS 单页有上限，超限目录有多页（P0-7）。
      // 本地/LAN/蓝牙单页即返回 nextToken=null，循环一轮即结束，行为不变。
      final entries = <FileEntry>[];
      String? pageToken;
      do {
        final page = await repo.list(path, pageToken: pageToken);
        if (generation != _loadGeneration || state.diskId != diskId) return;
        entries.addAll(page.entries);
        pageToken = page.nextToken;
      } while (pageToken != null);
      emit(state.copyWith(status: FileListStatus.ready, entries: entries));
    } catch (e) {
      if (generation != _loadGeneration || state.diskId != diskId) return;
      emit(state.copyWith(status: FileListStatus.error, error: e.toString()));
    }
  }

  void switchDisk(String diskId) {
    emit(FileListState(diskId: diskId));
    load('/');
  }

  Future<void> refresh() {
    _registry.repoFor(state.diskId)?.invalidateCache(state.path);
    return load(state.path);
  }

  void open(FileEntry entry) {
    if (entry.isDir) load(entry.path);
  }

  void goUp() {
    if (state.path == '/') return;
    final i = state.path.lastIndexOf('/');
    load(i <= 0 ? '/' : state.path.substring(0, i));
  }

  void setSort(FileSort sort) {
    if (state.sort == sort) {
      emit(state.copyWith(ascending: !state.ascending));
    } else {
      emit(state.copyWith(sort: sort, ascending: true));
    }
  }

  void search(String q) => emit(state.copyWith(query: q));

  void toggleHidden() => emit(state.copyWith(showHidden: !state.showHidden));

  void setViewMode(FileViewMode mode) => emit(state.copyWith(viewMode: mode));

  void navigateTo(String path) => load(path);

  void toggleSelect(String path) {
    final next = Set<String>.from(state.selected);
    next.contains(path) ? next.remove(path) : next.add(path);
    emit(state.copyWith(selected: next));
  }

  void clearSelection() => emit(state.copyWith(selected: {}));

  // ---- 标准增删改（DESIGN §3.6） ----

  String _join(String name) =>
      state.path == '/' ? '/$name' : '${state.path}/$name';

  /// 新建文件夹。
  Future<void> createFolder(String name) async {
    final repo = _registry.repoFor(state.diskId);
    if (repo == null) return;
    await repo.mkdir(_join(name));
    await refresh();
  }

  /// 重命名（同目录内改名）。
  Future<void> renameEntry(FileEntry entry, String newName) async {
    final repo = _registry.repoFor(state.diskId);
    if (repo == null) return;
    final dir = entry.path.substring(0, entry.path.lastIndexOf('/'));
    final to = dir.isEmpty ? '/$newName' : '$dir/$newName';
    await repo.rename(entry.path, to, isDir: entry.isDir);
    await refresh();
  }

  bool canRename(FileEntry entry) {
    final repo = _registry.repoFor(state.diskId);
    return repo != null && (!entry.isDir || repo.capabilities.realDirectory);
  }

  /// 批量删除（已二次确认后调用）。
  Future<DeleteEntriesResult> deleteEntries(List<FileEntry> entries) async {
    final repo = _registry.repoFor(state.diskId);
    if (repo == null) {
      return DeleteEntriesResult(0, {for (final e in entries) e.path: '盘不可用'});
    }
    var succeeded = 0;
    final failures = <String, String>{};
    for (final e in entries) {
      try {
        await repo.delete(e.path, isDir: e.isDir);
        succeeded++;
      } catch (error) {
        failures[e.path] = error.toString();
      }
    }
    clearSelection();
    await refresh();
    return DeleteEntriesResult(succeeded, failures);
  }
}

class DeleteEntriesResult {
  final int succeeded;
  final Map<String, String> failures;

  const DeleteEntriesResult(this.succeeded, this.failures);
}
