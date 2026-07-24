import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/disk/disk.dart';
import '../../core/atomic_file.dart';

/// 盘配置持久化（DESIGN §9）。非敏感配置存 JSON；OSS secret 不在此，
/// 由 CredentialStore（Keychain）单独保管。
class DiskStore {
  File? _file;

  Future<File> _ensureFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    _file = File(p.join(dir.path, 'disks.json'));
    return _file!;
  }

  Future<List<Disk>> load() async {
    final f = await _ensureFile();
    if (!await f.exists()) return [];
    try {
      final list = jsonDecode(await f.readAsString()) as List;
      return list.map((e) => _fromJson(e as Map<String, dynamic>)).toList();
    } catch (_) {
      return []; // 损坏则忽略，回退空
    }
  }

  Future<void> save(List<Disk> disks) async {
    final f = await _ensureFile();
    final data = disks.map(_toJson).toList();
    await writeStringAtomically(f, jsonEncode(data));
  }

  Map<String, dynamic> _toJson(Disk d) => {
    'id': d.id,
    'type': d.type.name,
    'nickname': d.nickname,
    'isDefault': d.isDefault,
    'isPinned': d.isPinned,
    'sortOrder': d.sortOrder,
    'config': d.config,
  };

  Disk _fromJson(Map<String, dynamic> m) => Disk(
    id: m['id'] as String,
    type: DiskType.values.byName(m['type'] as String),
    nickname: m['nickname'] as String,
    isDefault: m['isDefault'] as bool? ?? false,
    isPinned: m['isPinned'] as bool? ?? false,
    sortOrder: m['sortOrder'] as int? ?? 0,
    online: false,
    config: Map<String, dynamic>.from(m['config'] as Map? ?? {}),
  );
}
