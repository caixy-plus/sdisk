import 'dart:convert';
import 'dart:io' show HttpClient, HttpDate, HttpException;

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'oss_config.dart';

/// 阿里云 OSS 客户端：V1 签名（HMAC-SHA1）+ 流式读写（DESIGN §8.3）。
///
/// 签名串：
///   VERB\n Content-MD5\n Content-Type\n Date\n
///   CanonicalizedOSSHeaders CanonicalizedResource
/// Authorization: "OSS " + AccessKeyId + ":" + base64(hmac-sha1(secret, 串))
class OssClient {
  final OssConfig config;
  final String accessKeySecret;
  final http.Client _http;

  OssClient(this.config, this.accessKeySecret, {http.Client? client})
    : _http = client ?? _createDefaultClient();

  /// 非流式请求整体超时（R6）：list/delete/head/copy 等短请求不得无限挂起。
  static const Duration requestTimeout = Duration(seconds: 30);

  /// 流式读写不设整体超时（大文件合法耗时可达数分钟）；挂起连接靠
  /// 底层 HttpClient 的连接建立超时与空闲超时掐死。
  static http.Client _createDefaultClient() {
    final io = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 30);
    return IOClient(io);
  }

  /// 构造签名头。[key] 为对象键（list 操作传 ''）；[subResource] 如 '?acl'。
  Map<String, String> _signedHeaders({
    required String method,
    required String key,
    String contentType = '',
    Map<String, String> ossHeaders = const {},
    String subResource = '',
  }) {
    final date = HttpDate.format(DateTime.now().toUtc());

    final canonicalizedOssHeaders =
        (ossHeaders.entries.toList()..sort(
              (a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()),
            ))
            .map((e) => '${e.key.toLowerCase()}:${e.value}\n')
            .join();

    final canonicalizedResource = '/${config.bucket}/$key$subResource';

    final stringToSign =
        '$method\n' // VERB
        '\n' // Content-MD5（省略）
        '$contentType\n' // Content-Type
        '$date\n' // Date
        '$canonicalizedOssHeaders'
        '$canonicalizedResource';

    final signature = base64.encode(
      Hmac(
        sha1,
        utf8.encode(accessKeySecret),
      ).convert(utf8.encode(stringToSign)).bytes,
    );

    return {
      'Date': date,
      'Authorization': 'OSS ${config.accessKeyId}:$signature',
      if (contentType.isNotEmpty) 'Content-Type': contentType,
      ...ossHeaders,
    };
  }

  /// GET Bucket（ListObjects）。返回原始 XML 文本。
  Future<String> listObjects({
    required String prefix,
    String delimiter = '/',
    String? marker,
    int maxKeys = 200,
  }) async {
    final query = {
      'prefix': prefix,
      'delimiter': delimiter,
      'max-keys': '$maxKeys',
      'marker': ?marker,
    };
    final headers = _signedHeaders(method: 'GET', key: '');
    final resp = await _http
        .get(config.listUri(query), headers: headers)
        .timeout(requestTimeout);
    _ensure2xx(resp.statusCode, resp.body);
    return utf8.decode(resp.bodyBytes);
  }

  /// 流式读取（支持 Range）。
  Future<http.StreamedResponse> getObjectStream(
    String key, {
    int? offset,
    int? length,
  }) async {
    final req = http.Request('GET', config.uriForKey(key));
    req.headers.addAll(_signedHeaders(method: 'GET', key: key));
    if (offset != null) {
      final end = length != null ? '${offset + length - 1}' : '';
      req.headers['Range'] = 'bytes=$offset-$end';
    }
    final resp = await _http.send(req);
    if (resp.statusCode >= 300) {
      final body = await resp.stream.bytesToString();
      _ensure2xx(resp.statusCode, body);
    }
    return resp;
  }

  /// 流式写入（PutObject）。需预知 [contentLength]（DESIGN capabilities.writeRequiresFullSize）。
  ///
  /// 发送时对流经的数据增量计算 MD5（不缓冲全量），完成后与响应 ETag 比对
  /// （单块 PUT 的 ETag 即内容 MD5），不一致抛 [OssException]（DESIGN §6.3 写入并校验）。
  Future<void> putObjectStream(
    String key,
    Stream<List<int>> data,
    int contentLength, {
    String contentType = 'application/octet-stream',
  }) async {
    final req = http.StreamedRequest('PUT', config.uriForKey(key));
    req.headers.addAll(
      _signedHeaders(method: 'PUT', key: key, contentType: contentType),
    );
    req.contentLength = contentLength;
    final digest = _DigestAccumulator();
    final md5Sink = md5.startChunkedConversion(digest);
    data.listen(
      (chunk) {
        md5Sink.add(chunk);
        req.sink.add(chunk);
      },
      onDone: () {
        md5Sink.close();
        req.sink.close();
      },
      onError: req.sink.addError,
      cancelOnError: true,
    );
    final resp = await _http.send(req);
    if (resp.statusCode >= 300) {
      final body = await resp.stream.bytesToString();
      _ensure2xx(resp.statusCode, body);
    } else {
      await resp.stream.drain();
      // ETag 带引号需去除；服务端未返回 ETag 时无法校验，直接通过。
      final etag = resp.headers['etag']?.replaceAll('"', '');
      final local = digest.value?.toString();
      if (etag != null && local != null && etag.toLowerCase() != local) {
        throw OssException(
          '写入校验失败：服务端 ETag（$etag）与内容 MD5（$local）不一致',
          resp.statusCode,
          'ChecksumMismatch',
        );
      }
    }
  }

  Future<void> deleteObject(String key) async {
    final resp = await _http
        .delete(
          config.uriForKey(key),
          headers: _signedHeaders(method: 'DELETE', key: key),
        )
        .timeout(requestTimeout);
    _ensure2xx(resp.statusCode, resp.body);
  }

  /// 复制对象（rename = copy + delete）。
  Future<void> copyObject(String srcKey, String dstKey) async {
    // copy-source 的对象名必须逐段 URL 编码：非 ASCII 头值 dart:io 直接抛错，
    // 空格/?/# 会被服务端误解析。签名与实际发送的头共用同一编码值。
    final encodedSrc = srcKey.split('/').map(Uri.encodeComponent).join('/');
    final headers = _signedHeaders(
      method: 'PUT',
      key: dstKey,
      ossHeaders: {'x-oss-copy-source': '/${config.bucket}/$encodedSrc'},
    );
    final resp = await _http
        .put(config.uriForKey(dstKey), headers: headers)
        .timeout(requestTimeout);
    _ensure2xx(resp.statusCode, resp.body);
  }

  /// HEAD 对象元数据。返回响应头（Content-Length / Last-Modified / ETag）。
  Future<Map<String, String>> headObject(String key) async {
    final req = http.Request('HEAD', config.uriForKey(key));
    req.headers.addAll(_signedHeaders(method: 'HEAD', key: key));
    final resp = await _http.send(req).timeout(requestTimeout);
    if (resp.statusCode >= 300) {
      _ensure2xx(resp.statusCode, 'HEAD $key 失败');
    }
    await resp.stream.drain();
    return resp.headers;
  }

  /// 连通性探测（DESIGN §12.2）：列举 1 个对象验证鉴权与可达性。
  Future<void> probe() async {
    await listObjects(prefix: '', maxKeys: 1);
  }

  void _ensure2xx(int status, String body) {
    if (status >= 200 && status < 300) return;
    // 错误分类（DESIGN §12.3）
    final code = _extractTag(body, 'Code');
    if (status == 403) {
      throw OssException('鉴权失败或权限不足（403 ${code ?? ''}）', status, code);
    }
    if (status == 404) {
      throw OssException('对象或 Bucket 不存在（404 ${code ?? ''}）', status, code);
    }
    if (status == 429 || status == 503) {
      throw OssException('请求过于频繁，稍后重试（$status）', status, code);
    }
    throw OssException('OSS 请求失败（$status ${code ?? ''}）', status, code);
  }

  String? _extractTag(String xml, String tag) {
    final m = RegExp('<$tag>(.*?)</$tag>').firstMatch(xml);
    return m?.group(1);
  }

  void close() => _http.close();
}

/// 收集 crypto 增量哈希最终结果的简易 Sink。
class _DigestAccumulator implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

class OssException implements HttpException {
  @override
  final String message;
  final int statusCode;
  final String? code;
  OssException(this.message, this.statusCode, this.code);

  @override
  Uri? get uri => null;

  @override
  String toString() => message;
}
