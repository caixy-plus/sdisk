import 'package:flutter/material.dart';

import '../../core/format.dart';
import '../../domain/disk/file_entry.dart';
import 'file_list_cubit.dart';

/// 文件管理标准增删改的对话框（DESIGN §3.6/§6.6）。
class FileOps {
  /// 新建文件夹。
  static Future<void> newFolder(
    BuildContext context,
    FileListCubit cubit,
  ) async {
    final name = await _promptName(context, title: '新建文件夹', hint: '文件夹名称');
    if (name == null || name.isEmpty) return;
    try {
      await cubit.createFolder(name);
    } catch (e) {
      if (context.mounted) _toast(context, '新建失败：$e');
    }
  }

  /// 重命名。
  static Future<void> rename(
    BuildContext context,
    FileListCubit cubit,
    FileEntry entry,
  ) async {
    final name = await _promptName(
      context,
      title: '重命名',
      hint: '新名称',
      initial: entry.name,
    );
    if (name == null || name.isEmpty || name == entry.name) return;
    try {
      await cubit.renameEntry(entry, name);
    } catch (e) {
      if (context.mounted) _toast(context, '重命名失败：$e');
    }
  }

  /// 删除（二次确认，DESIGN §6.6）。
  static Future<void> delete(
    BuildContext context,
    FileListCubit cubit,
    List<FileEntry> entries,
  ) async {
    if (entries.isEmpty) return;
    final totalBytes = entries.fold<int>(0, (s, e) => s + (e.size ?? 0));
    final hasDir = entries.any((e) => e.isDir);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认删除'),
        content: Text(
          '将永久删除 ${entries.length} 项'
          '${totalBytes > 0 ? '（共 ${formatSize(totalBytes)}）' : ''}'
          '${hasDir ? '，含文件夹及其内容' : ''}。\n此操作不可恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final result = await cubit.deleteEntries(entries);
      if (!context.mounted) return;
      if (result.failures.isEmpty) {
        _toast(context, '已删除 ${result.succeeded} 项');
      } else {
        _toast(
          context,
          '已删除 ${result.succeeded} 项，失败 ${result.failures.length} 项：'
          '${result.failures.keys.join('、')}',
        );
      }
    } catch (e) {
      if (context.mounted) _toast(context, '删除失败：$e');
    }
  }

  static Future<String?> _promptName(
    BuildContext context, {
    required String title,
    required String hint,
    String initial = '',
  }) {
    final controller = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('确定'),
          ),
        ],
      ),
    ).whenComplete(controller.dispose);
  }

  static void _toast(BuildContext context, String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}
