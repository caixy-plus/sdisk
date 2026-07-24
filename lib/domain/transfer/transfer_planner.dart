import '../disk/disk_repository.dart';
import '../disk/file_entry.dart';
import 'transfer_task.dart';

/// 把用户选中的条目（含目录）展开为扁平的 [TransferItem] 列表（DESIGN §3.7）。
///
/// 目录递归列举，保留相对路径；目标路径在 [dstBaseDir] 下重建同名结构。
/// OSS 无需显式建目录（写对象隐式建前缀），本地写入时自动创建父目录。
class TransferPlanner {
  final DiskRepository src;

  TransferPlanner(this.src);

  /// [entries] 为同一目录下选中的条目；[dstBaseDir] 为目标盘内目录（'/' 结尾或根）。
  Future<List<TransferItem>> plan(
    List<FileEntry> entries,
    String dstBaseDir,
  ) async {
    final base = dstBaseDir.endsWith('/')
        ? dstBaseDir.substring(0, dstBaseDir.length - 1)
        : (dstBaseDir == '/' ? '' : dstBaseDir);
    final items = <TransferItem>[];
    for (final e in entries) {
      if (e.isDir) {
        items.add(
          TransferItem(
            srcPath: e.path,
            dstPath: '$base/${e.name}',
            size: 0,
            isDirectory: true,
          ),
        );
        await _walk(e.path, '$base/${e.name}', items);
      } else {
        items.add(
          TransferItem(
            srcPath: e.path,
            dstPath: '$base/${e.name}',
            size: e.size ?? 0,
          ),
        );
      }
    }
    return items;
  }

  Future<void> _walk(
    String srcDir,
    String dstDir,
    List<TransferItem> out,
  ) async {
    String? token;
    do {
      final page = await src.list(srcDir, pageToken: token);
      for (final e in page.entries) {
        if (e.isDir) {
          out.add(
            TransferItem(
              srcPath: e.path,
              dstPath: '$dstDir/${e.name}',
              size: 0,
              isDirectory: true,
            ),
          );
          await _walk(e.path, '$dstDir/${e.name}', out);
        } else {
          out.add(
            TransferItem(
              srcPath: e.path,
              dstPath: '$dstDir/${e.name}',
              size: e.size ?? 0,
            ),
          );
        }
      }
      token = page.nextToken;
    } while (token != null);
  }
}
