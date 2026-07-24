import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'lan_join_event.dart';
import 'lan_protocol.dart';

/// 局域网共享服务端（DESIGN §3.4 "共享本机"）。
///
/// 暴露 [rootPath] 下文件的 HTTP 读写，令牌鉴权；并在 UDP 端口应答发现探测。
/// 文件操作做 '..' 穿越防护（DESIGN §11.3）。
class LanServer {
  HttpServer? _http;
  RawDatagramSocket? _udp;
  String _rootPath = '';
  String _token = '';
  String _name = '';
  String? _cachedIp;

  /// 共享根的真实路径（R9）：root 自身可能经符号链接（如 macOS
  /// /tmp → /private/tmp），词法 root 与真实路径比对会误判，启动时解析一次。
  String _rootRealPath = '';

  /// 令牌防爆破（R8）：每 IP 连续失败计数与锁定。
  final _authGuard = LanAuthGuard();
  final _joinController = StreamController<LanJoinEvent>.broadcast();
  final _joinedClients = <String>{};

  bool get isRunning => _http != null;
  String get name => _name;
  String get token => _token;
  String get sharedRootPath => _rootPath;
  int get port => LanProtocol.httpPort;

  /// 客户端首次携带有效令牌访问时推送（供共享端 UI 通知）。
  Stream<LanJoinEvent> get joinStream => _joinController.stream;

  /// 启动时解析并缓存的局域网 IPv4，供面板重开时同步显示。
  String? get cachedIp => _cachedIp;

  Future<String?> currentIp() async {
    final ip = await _wifiIpv4();
    if (ip != null) _cachedIp = ip;
    return ip ?? _cachedIp;
  }

  Future<void> start({
    required String rootPath,
    required String token,
    required String name,
  }) async {
    if (isRunning) await stop();
    _rootPath = rootPath;
    try {
      _rootRealPath = await Directory(rootPath).resolveSymbolicLinks();
    } catch (_) {
      _rootRealPath = rootPath;
    }
    _token = token;
    _name = name;

    final handler = const Pipeline().addMiddleware(_auth()).addHandler(_route);
    _http = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);

    await _startDiscoveryResponder();
    _cachedIp = await _wifiIpv4();
  }

  Future<void> stop() async {
    await _http?.close(force: true);
    _http = null;
    _udp?.close();
    _udp = null;
    _rootPath = '';
    _rootRealPath = '';
    _token = '';
    _name = '';
    _cachedIp = null;
    _joinedClients.clear();
    _authGuard.clear();
  }

  void _recordJoin(Request req) {
    final ip = _clientIp(req);
    if (ip == null || _joinedClients.contains(ip)) return;
    _joinedClients.add(ip);
    _joinController.add(
      LanJoinEvent(clientHost: ip, at: DateTime.now().toUtc()),
    );
  }

  static String? _clientIp(Request req) {
    final httpReq = req.context['shelf.io.request'];
    if (httpReq is HttpRequest) {
      return httpReq.connectionInfo?.remoteAddress.address;
    }
    return null;
  }

  // ---- 鉴权 ----
  Middleware _auth() => (Handler inner) {
    return (Request req) {
      if (req.url.path == 'ping') return inner(req);
      if (_token.isEmpty) return inner(req);
      final t = req.headers[LanProtocol.tokenHeader];
      // R8：连续失败达阈值后该 IP 锁定 60s，期间一律 403（含正确令牌）。
      if (!_authGuard.verify(_clientIp(req) ?? '', t == _token)) {
        return Response.forbidden('invalid token');
      }
      _recordJoin(req);
      return inner(req);
    };
  };

  // ---- 路由 ----
  Future<Response> _route(Request req) async {
    final path = '/${req.url.path}';
    try {
      switch (path) {
        case LanProtocol.pPing:
          return Response.ok(jsonEncode({'name': _name}));
        case LanProtocol.pList:
          return await _handleList(req);
        case LanProtocol.pFile:
          if (req.method == 'GET') return await _handleDownload(req);
          if (req.method == 'PUT') return await _handleUpload(req);
          if (req.method == 'DELETE') return await _handleDelete(req);
          return Response(405);
        case LanProtocol.pMkdir:
          return await _handleMkdir(req);
        case LanProtocol.pRename:
          return await _handleRename(req);
        default:
          return Response.notFound('no route');
      }
    } catch (e) {
      return Response.internalServerError(body: '$e');
    }
  }

  String _resolve(String diskPath) {
    final normalized = p.normalize('/${diskPath.replaceAll('\\', '/')}');
    final rel = normalized == '/' ? '' : normalized.substring(1);
    final full = p.normalize(p.join(_rootPath, rel));
    if (!p.isWithin(_rootPath, full) && !p.equals(_rootPath, full)) {
      throw const FileSystemException('路径越界');
    }
    return full;
  }

  /// 解析 [fullPath] 的真实路径并校验仍在共享根内（R9）：root 内指向
  /// 外部的符号链接能绕过 [_resolve] 的纯词法校验，命中项必须对真实
  /// 路径再校验一次。[realRoot] 为共享根的真实路径。
  ///
  /// [fullPath] 必须已存在；不存在的路径（如 PUT 新文件）由调用方
  /// 改为传入其父目录。仅对命中项调用，避免全目录逐项解析的开销。
  static Future<String> resolveWithinRoot(
    String realRoot,
    String fullPath,
  ) async {
    final real = await File(fullPath).resolveSymbolicLinks();
    if (!p.isWithin(realRoot, real) && !p.equals(realRoot, real)) {
      throw const FileSystemException('路径越界');
    }
    return real;
  }

  Future<Response> _handleList(Request req) async {
    final dir = Directory(_resolve(req.url.queryParameters['path'] ?? '/'));
    if (!await dir.exists()) return Response.notFound('no dir');
    // R9：命中已存在目录，解析真实路径再校验，封堵符号链接越界。
    final realDir = Directory(await resolveWithinRoot(_rootRealPath, dir.path));
    final entries = <Map<String, dynamic>>[];
    await for (final e in realDir.list(followLinks: false)) {
      // 损坏的符号链接 stat 会抛异常：跳过该条目，而非整个请求 500（P1-10）。
      late final FileStat st;
      try {
        st = await e.stat();
      } catch (_) {
        continue;
      }
      final isDir = st.type == FileSystemEntityType.directory;
      entries.add({
        'name': p.basename(e.path),
        'isDir': isDir,
        'size': isDir ? null : st.size,
        'mtime': st.modified.toUtc().toIso8601String(),
      });
    }
    return Response.ok(
      jsonEncode({'entries': entries}),
      headers: {'content-type': 'application/json'},
    );
  }

  /// 解析 Range 头为字节闭区间 [LanRange]；非法或不可满足时返回 null。
  ///
  /// 支持 bytes=start-end、bytes=start-、bytes=-N（最后 N 字节），
  /// 越界端点按文件长度 clamp；不支持多区间。空文件任何范围都不可满足。
  static LanRange? parseRange(String header, int length) {
    if (!header.startsWith('bytes=') || length <= 0) return null;
    final spec = header.substring(6).trim();
    if (spec.contains(',')) return null; // 多区间不支持
    final dash = spec.indexOf('-');
    if (dash < 0) return null;
    final startPart = spec.substring(0, dash).trim();
    final endPart = spec.substring(dash + 1).trim();
    if (startPart.isEmpty) {
      // 后缀范围：取文件最后 N 字节
      final n = int.tryParse(endPart);
      if (n == null || n <= 0) return null;
      return LanRange(n >= length ? 0 : length - n, length - 1);
    }
    final start = int.tryParse(startPart);
    if (start == null || start < 0 || start >= length) return null;
    if (endPart.isEmpty) return LanRange(start, length - 1);
    final end = int.tryParse(endPart);
    if (end == null || end < start) return null;
    return LanRange(start, end >= length ? length - 1 : end);
  }

  Future<Response> _handleDownload(Request req) async {
    final lexical = File(_resolve(req.url.queryParameters['path'] ?? ''));
    if (!await lexical.exists()) return Response.notFound('no file');
    // R9：命中已存在文件，解析真实路径再校验，封堵符号链接越界。
    final file = File(await resolveWithinRoot(_rootRealPath, lexical.path));
    final len = await file.length();
    // Range 支持（DESIGN §7.1 局域网 Range）；非法范围应答 416（P1-9）。
    final range = req.headers['range'];
    if (range != null && range.startsWith('bytes=')) {
      final r = parseRange(range, len);
      if (r == null) {
        return Response(
          416,
          body: 'requested range not satisfiable',
          headers: {'content-range': 'bytes */$len'},
        );
      }
      return Response(
        206,
        body: file.openRead(r.start, r.end + 1),
        headers: {
          'content-range': 'bytes ${r.start}-${r.end}/$len',
          'content-length': '${r.end - r.start + 1}',
          'accept-ranges': 'bytes',
        },
      );
    }
    return Response.ok(
      file.openRead(),
      headers: {'content-length': '$len', 'accept-ranges': 'bytes'},
    );
  }

  Future<Response> _handleUpload(Request req) async {
    final file = File(_resolve(req.url.queryParameters['path'] ?? ''));
    await file.parent.create(recursive: true);
    // R9：PUT 目标本身可能不存在，解析其父目录真实路径校验越界；
    // 已存在的符号链接目标会被随后的 tmp rename 整体替换，不写穿。
    await resolveWithinRoot(_rootRealPath, file.parent.path);
    final tmp = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.part',
    );
    final sink = tmp.openWrite();
    try {
      await sink.addStream(req.read());
      await sink.flush();
      await sink.close();
      await tmp.rename(file.path);
      return Response.ok('ok');
    } catch (e) {
      await sink.close();
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
  }

  Future<Response> _handleDelete(Request req) async {
    final target = _resolve(req.url.queryParameters['path'] ?? '');
    final type = await FileSystemEntity.type(target);
    if (type == FileSystemEntityType.directory) {
      await Directory(target).delete(recursive: true);
    } else {
      await File(target).delete();
    }
    return Response.ok('ok');
  }

  Future<Response> _handleMkdir(Request req) async {
    await Directory(
      _resolve(req.url.queryParameters['path'] ?? ''),
    ).create(recursive: true);
    return Response.ok('ok');
  }

  Future<Response> _handleRename(Request req) async {
    final from = _resolve(req.url.queryParameters['from'] ?? '');
    final to = _resolve(req.url.queryParameters['to'] ?? '');
    final type = await FileSystemEntity.type(from);
    if (type == FileSystemEntityType.directory) {
      await Directory(from).rename(to);
    } else {
      await File(from).rename(to);
    }
    return Response.ok('ok');
  }

  // ---- UDP 发现应答 ----
  Future<void> _startDiscoveryResponder() async {
    _udp = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      LanProtocol.discoveryPort,
    );
    _udp!.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = _udp!.receive();
      if (dg == null) return;
      final msg = utf8.decode(dg.data, allowMalformed: true);
      if (!msg.startsWith(LanProtocol.discoverProbe)) return;
      final reply =
          LanProtocol.discoverReply +
          jsonEncode({
            'name': _name,
            'port': port,
            'needsAuth': _token.isNotEmpty,
          });
      _udp!.send(utf8.encode(reply), dg.address, dg.port);
    });
  }

  static Future<String?> _wifiIpv4() async {
    final ifaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    final all = [
      for (final i in ifaces)
        for (final a in i.addresses) a.address,
    ];
    // 优先真实 WiFi 网段（192.168/10.x），其次 172.x（常为虚拟/容器网卡），
    // 最后任意。避免挑到 172.19.0.1 这类不可达的虚拟接口。
    String? pick(bool Function(String) test) => all
        .where(test)
        .cast<String?>()
        .firstWhere((e) => true, orElse: () => null);
    return pick((ip) => ip.startsWith('192.168.') || ip.startsWith('10.')) ??
        pick((ip) => ip.startsWith('172.')) ??
        (all.isNotEmpty ? all.first : null);
  }
}

/// Range 解析结果：字节闭区间（两端含端点）。
class LanRange {
  final int start;
  final int end;

  const LanRange(this.start, this.end);
}

/// 令牌防爆破（R8）：6 位数字令牌熵低，按客户端 IP 记连续失败次数，
/// 达 [maxFailures] 后锁定 [lockoutDuration]（期间一律拒绝，含正确令牌）；
/// 成功验证清零计数。内存实现，[failureWindow] 外的沉寂条目按时间惰性
/// 清理，防止 Map 无限增长。
class LanAuthGuard {
  static const int maxFailures = 10;
  static const Duration lockoutDuration = Duration(seconds: 60);

  /// 连续失败的有效窗口：超出后视为新的序列。
  static const Duration failureWindow = Duration(minutes: 10);

  final _entries = <String, _AuthAttempt>{};

  /// 记录一次令牌验证（[success] 为令牌比对结果），返回是否放行。
  bool verify(String ip, bool success, {DateTime? at}) {
    final now = at ?? DateTime.now();
    _sweep(now);
    final lockedUntil = _entries[ip]?.lockedUntil;
    if (lockedUntil != null && now.isBefore(lockedUntil)) return false;
    if (success) {
      _entries.remove(ip);
      return true;
    }
    final entry = _entries.putIfAbsent(ip, _AuthAttempt.new);
    if (now.difference(entry.lastFailureAt) > failureWindow) {
      entry.failures = 0;
    }
    entry.failures++;
    entry.lastFailureAt = now;
    if (entry.failures >= maxFailures) {
      entry.lockedUntil = now.add(lockoutDuration);
    }
    return false;
  }

  /// 惰性清理：过期锁定与窗口外沉寂条目。
  void _sweep(DateTime now) {
    _entries.removeWhere((_, e) {
      final until = e.lockedUntil;
      if (until != null) return now.isAfter(until);
      return now.difference(e.lastFailureAt) > failureWindow;
    });
  }

  void clear() => _entries.clear();
}

class _AuthAttempt {
  int failures = 0;
  DateTime lastFailureAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? lockedUntil;
}
