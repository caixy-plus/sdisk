import 'dart:io' show HttpDate;
import 'dart:typed_data';

import 'package:xml/xml.dart';

import '../../domain/disk/disk.dart';
import '../../domain/disk/disk_capabilities.dart';
import '../../domain/disk/disk_repository.dart';
import '../../domain/disk/file_entry.dart';
import 'oss_client.dart';

/// 阿里云 OSS 盘实现（DESIGN §2.3/§3.2）。
///
/// 关键适配：OSS 无真实目录，用前缀 + delimiter='/' 模拟。
/// - 目录(isPrefix=true) 来自 CommonPrefixes；文件来自 Contents。
/// - mkdir = 写 'path/' 零字节占位对象。
/// - 文件 rename = copy+delete（非原子）；目录前缀不支持重命名。
/// - 删除"目录" = 递归列举 + 逐个删除（非原子，可能部分失败）。
class OssDiskRepository implements DiskRepository {
  static const _cacheTtl = Duration(seconds: 30);

  @override
  final Disk disk;
  final OssClient client;
  final Map<String, _CachedPage> _listCache = {};
  final Map<String, Future<FilePage>> _inflightLists = {};

  OssDiskRepository(this.disk, this.client);

  @override
  DiskCapabilities get capabilities => DiskCapabilities.oss;

  /// 盘内绝对路径('/a/b') → OSS key 前缀('a/b/')。根 '/' → ''。
  String _prefixFor(String path) {
    final t = path.replaceAll(RegExp(r'^/+'), '');
    if (t.isEmpty) return '';
    return t.endsWith('/') ? t : '$t/';
  }

  /// 盘内文件路径 → OSS object key（去首斜杠，不加尾斜杠）。
  String _keyFor(String path) => path.replaceAll(RegExp(r'^/+'), '');

  @override
  Future<FilePage> list(String path, {String? pageToken, int pageSize = 200}) {
    final key = '$path\u0000${pageToken ?? ''}\u0000$pageSize';
    final cached = _listCache[key];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return Future.value(cached.page);
    }
    final inflight = _inflightLists[key];
    if (inflight != null) return inflight;

    final request = _listRemote(path, pageToken: pageToken, pageSize: pageSize);
    _inflightLists[key] = request;
    return request
        .then((page) {
          _listCache[key] = _CachedPage(page, DateTime.now().add(_cacheTtl));
          return page;
        })
        .whenComplete(() => _inflightLists.remove(key));
  }

  Future<FilePage> _listRemote(
    String path, {
    String? pageToken,
    int pageSize = 200,
  }) async {
    final prefix = _prefixFor(path);
    final xml = await client.listObjects(
      prefix: prefix,
      marker: pageToken,
      maxKeys: pageSize,
    );
    final doc = XmlDocument.parse(xml);
    final root = doc.rootElement;
    final entries = <FileEntry>[];

    // CommonPrefixes 本身不带时间。对真实存在的 path/ 占位对象做 HEAD，
    // 将其 Last-Modified 作为 SDisk 目录时间；自然形成的前缀仍为 null。
    final directoryPrefixes = root
        .findElements('CommonPrefixes')
        .map((cp) => cp.getElement('Prefix')?.innerText ?? '')
        .where((p) => p.isNotEmpty)
        .toList();
    for (var start = 0; start < directoryPrefixes.length; start += 6) {
      final batch = directoryPrefixes.skip(start).take(6);
      final directories = await Future.wait(
        batch.map((p) async {
          final name = p.substring(prefix.length).replaceAll('/', '');
          if (name.isEmpty) return null;
          return FileEntry(
            diskId: disk.id,
            path: '/${p.substring(0, p.length - 1)}',
            name: name,
            isDir: true,
            isPrefix: true,
            mtimeUtc: await _placeholderMtime(p),
          );
        }),
      );
      entries.addAll(directories.whereType<FileEntry>());
    }

    // Contents → 文件（跳过占位目录对象本身，即 key == prefix）
    for (final c in root.findElements('Contents')) {
      final key = c.getElement('Key')?.innerText ?? '';
      if (key.isEmpty || key == prefix) continue;
      final name = key.substring(prefix.length);
      if (name.isEmpty || name.endsWith('/')) continue;
      entries.add(
        FileEntry(
          diskId: disk.id,
          path: '/$key',
          name: name,
          isDir: false,
          size: int.tryParse(c.getElement('Size')?.innerText ?? ''),
          mtimeUtc: DateTime.tryParse(
            c.getElement('LastModified')?.innerText ?? '',
          )?.toUtc(),
          etag: c.getElement('ETag')?.innerText.replaceAll('"', ''),
          storageClass: c.getElement('StorageClass')?.innerText,
        ),
      );
    }

    final truncated =
        root.getElement('IsTruncated')?.innerText.toLowerCase() == 'true';
    final nextMarker = root.getElement('NextMarker')?.innerText;
    if (truncated && (nextMarker == null || nextMarker.isEmpty)) {
      throw const FormatException('OSS 分页响应已截断但缺少 NextMarker');
    }
    return FilePage(entries, nextToken: truncated ? nextMarker : null);
  }

  @override
  void invalidateCache([String? path]) {
    if (path == null) {
      _listCache.clear();
      return;
    }
    _listCache.removeWhere((key, _) => key.startsWith('$path\u0000'));
  }

  @override
  Future<FileEntry> stat(String path) async {
    final key = _keyFor(path);
    final h = await client.headObject(key);
    return FileEntry(
      diskId: disk.id,
      path: path,
      name: key.split('/').last,
      isDir: false,
      size: int.tryParse(h['content-length'] ?? ''),
      mtimeUtc: _parseHttpDate(h['last-modified']),
      etag: h['etag']?.replaceAll('"', ''),
    );
  }

  @override
  Stream<List<int>> read(String path, {int? offset, int? length}) async* {
    final resp = await client.getObjectStream(
      _keyFor(path),
      offset: offset,
      length: length,
    );
    yield* resp.stream;
  }

  @override
  Future<void> write(
    String path,
    Stream<List<int>> data, {
    int? knownSize,
  }) async {
    if (knownSize == null) {
      throw ArgumentError('OSS 写入需预知大小（writeRequiresFullSize）');
    }
    await client.putObjectStream(_keyFor(path), data, knownSize);
    invalidateCache(_parentPath(path));
  }

  @override
  Future<void> delete(String path, {bool isDir = false}) async {
    final key = _keyFor(path);
    // 伪目录：递归列举 + 逐个删除（DESIGN §2.3，非原子）。
    if (isDir || path.endsWith('/')) {
      await _deleteRecursive('${key.replaceAll(RegExp(r'/+$'), '')}/');
    } else {
      await client.deleteObject(key);
    }
    invalidateCache(_parentPath(path));
    if (isDir) invalidateCache(path);
  }

  Future<void> _deleteRecursive(String prefix) async {
    String? marker;
    do {
      final xml = await client.listObjects(
        prefix: prefix,
        delimiter: '',
        marker: marker,
        maxKeys: 1000,
      );
      final doc = XmlDocument.parse(xml);
      for (final c in doc.rootElement.findElements('Contents')) {
        final key = c.getElement('Key')?.innerText ?? '';
        if (key.isNotEmpty) await client.deleteObject(key);
      }
      final truncated =
          doc.rootElement.getElement('IsTruncated')?.innerText.toLowerCase() ==
          'true';
      marker = truncated
          ? doc.rootElement.getElement('NextMarker')?.innerText
          : null;
      if (truncated && (marker == null || marker.isEmpty)) {
        throw const FormatException('OSS 递归删除分页响应缺少 NextMarker');
      }
    } while (marker != null && marker.isNotEmpty);
  }

  Future<DateTime?> _placeholderMtime(String key) async {
    try {
      final headers = await client.headObject(key);
      return _parseHttpDate(headers['last-modified']);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> rename(String from, String to, {bool isDir = false}) async {
    if (isDir) {
      throw UnsupportedError('OSS 文件夹是对象前缀，不支持重命名');
    }
    await client.copyObject(_keyFor(from), _keyFor(to));
    try {
      await client.deleteObject(_keyFor(from));
    } catch (e) {
      invalidateCache(_parentPath(from));
      invalidateCache(_parentPath(to));
      throw StateError('已复制到目标，但源对象删除失败，请手动清理：$e');
    }
    invalidateCache(_parentPath(from));
    invalidateCache(_parentPath(to));
  }

  @override
  Future<void> mkdir(String path) async {
    // OSS 无真实目录：写一个尾斜杠零字节对象作为前缀占位。
    final key = _prefixFor(path);
    await client.putObjectStream(key, const Stream.empty(), 0);
    invalidateCache(_parentPath(path));
  }

  @override
  Future<bool> probe() async {
    try {
      await client.probe();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Uint8List?> thumbnail(String path) async => null;

  DateTime? _parseHttpDate(String? v) {
    if (v == null) return null;
    try {
      return HttpDate.parse(v).toUtc();
    } catch (_) {
      return null;
    }
  }

  String _parentPath(String path) {
    final normalized = path.replaceAll(RegExp(r'/+$'), '');
    final slash = normalized.lastIndexOf('/');
    return slash <= 0 ? '/' : normalized.substring(0, slash);
  }
}

class _CachedPage {
  final FilePage page;
  final DateTime expiresAt;

  const _CachedPage(this.page, this.expiresAt);
}
