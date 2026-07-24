import 'dart:convert';
import 'dart:io' show HttpClient, HttpException;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../../domain/disk/disk.dart';
import '../../domain/disk/disk_capabilities.dart';
import '../../domain/disk/disk_repository.dart';
import '../../domain/disk/file_entry.dart';
import 'lan_protocol.dart';

/// 局域网共享盘（DESIGN §3.4）。通过 HTTP 对接对端 [LanServer]。
class LanDiskRepository implements DiskRepository {
  @override
  final Disk disk;
  final String host;
  final int port;
  final String token;
  final http.Client _http;

  LanDiskRepository(
    this.disk, {
    required this.host,
    required this.port,
    required this.token,
    http.Client? client,
  }) : _http = client ?? _createDefaultClient();

  /// 非流式请求整体超时（R6）：list/delete/rename/mkdir 不得无限挂起。
  static const Duration requestTimeout = Duration(seconds: 30);

  /// 流式读写不设整体超时（大文件合法耗时可达数分钟）；挂起连接靠
  /// 底层 HttpClient 的连接建立超时与空闲超时掐死。
  static http.Client _createDefaultClient() {
    final io = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 30);
    return IOClient(io);
  }

  @override
  DiskCapabilities get capabilities => DiskCapabilities.lan;

  @override
  void invalidateCache([String? path]) {}

  Uri _uri(String path, [Map<String, String>? q]) =>
      Uri.http('$host:$port', path, q);

  Map<String, String> get _headers =>
      token.isEmpty ? {} : {LanProtocol.tokenHeader: token};

  @override
  Future<FilePage> list(
    String path, {
    String? pageToken,
    int pageSize = 200,
  }) async {
    final resp = await _http
        .get(_uri(LanProtocol.pList, {'path': path}), headers: _headers)
        .timeout(requestTimeout);
    _ensure2xx(resp.statusCode, resp.body);
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final entries = (data['entries'] as List).map((e) {
      final m = e as Map<String, dynamic>;
      final name = m['name'] as String;
      final childPath = path == '/' ? '/$name' : '$path/$name';
      return FileEntry(
        diskId: disk.id,
        path: childPath,
        name: name,
        isDir: m['isDir'] as bool,
        size: m['size'] as int?,
        mtimeUtc: DateTime.tryParse(m['mtime'] as String? ?? '')?.toUtc(),
      );
    }).toList();
    return FilePage(entries);
  }

  @override
  Future<FileEntry> stat(String path) async {
    // 简化：通过父目录列举定位（服务端未单独提供 stat）。
    final parent = path.substring(0, path.lastIndexOf('/'));
    final page = await list(parent.isEmpty ? '/' : parent);
    // 不存在时与 404 语义一致地抛错，而非返回幻影条目（P1-4）。
    return page.entries.firstWhere(
      (e) => e.path == path,
      orElse: () => throw HttpException('文件或目录不存在：$path'),
    );
  }

  @override
  Stream<List<int>> read(String path, {int? offset, int? length}) async* {
    final req = http.Request('GET', _uri(LanProtocol.pFile, {'path': path}));
    req.headers.addAll(_headers);
    if (offset != null) {
      final end = length != null ? '${offset + length - 1}' : '';
      req.headers['range'] = 'bytes=$offset-$end';
    }
    final resp = await _http.send(req);
    if (resp.statusCode >= 300) {
      _ensure2xx(resp.statusCode, await resp.stream.bytesToString());
    }
    yield* resp.stream;
  }

  @override
  Future<void> write(
    String path,
    Stream<List<int>> data, {
    int? knownSize,
  }) async {
    final req = http.StreamedRequest(
      'PUT',
      _uri(LanProtocol.pFile, {'path': path}),
    );
    req.headers.addAll(_headers);
    if (knownSize != null) req.contentLength = knownSize;
    data.listen(
      req.sink.add,
      onDone: req.sink.close,
      onError: req.sink.addError,
      cancelOnError: true,
    );
    final resp = await _http.send(req);
    if (resp.statusCode >= 300) {
      _ensure2xx(resp.statusCode, await resp.stream.bytesToString());
    } else {
      await resp.stream.drain();
    }
  }

  @override
  Future<void> delete(String path, {bool isDir = false}) async {
    final resp = await _http
        .delete(_uri(LanProtocol.pFile, {'path': path}), headers: _headers)
        .timeout(requestTimeout);
    _ensure2xx(resp.statusCode, resp.body);
  }

  @override
  Future<void> rename(String from, String to, {bool isDir = false}) async {
    final resp = await _http
        .post(
          _uri(LanProtocol.pRename, {'from': from, 'to': to}),
          headers: _headers,
        )
        .timeout(requestTimeout);
    _ensure2xx(resp.statusCode, resp.body);
  }

  @override
  Future<void> mkdir(String path) async {
    final resp = await _http
        .post(_uri(LanProtocol.pMkdir, {'path': path}), headers: _headers)
        .timeout(requestTimeout);
    _ensure2xx(resp.statusCode, resp.body);
  }

  @override
  Future<bool> probe() async {
    try {
      final resp = await _http
          .get(_uri(LanProtocol.pPing))
          .timeout(const Duration(seconds: 3));
      return resp.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<Uint8List?> thumbnail(String path) async => null;

  void _ensure2xx(int status, String body) {
    if (status >= 200 && status < 300) return;
    if (status == 403) throw const HttpException('访问令牌无效或权限不足');
    if (status == 404) throw const HttpException('文件或目录不存在');
    throw HttpException('局域网请求失败（$status）');
  }
}
