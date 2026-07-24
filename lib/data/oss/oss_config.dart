/// OSS 连接配置（DESIGN §3.1/§9）。AK secret 不进此模型，
/// 经 flutter_secure_storage 加密存储，仅在会话内由 Repository 持有。
class OssConfig {
  final String bucket;

  /// 形如 oss-cn-hangzhou.aliyuncs.com（不含 bucket 前缀、不含协议）。
  final String endpoint;
  final String accessKeyId;

  OssConfig({
    required this.bucket,
    required String endpoint,
    required this.accessKeyId,
  }) : endpoint = normalizeEndpoint(endpoint);

  /// 规范化 endpoint：去首尾空白，剥离 http(s):// 前缀与首个 '/' 起的
  /// 路径/尾斜杠，避免用户粘贴完整 URL 后拼出非法 host。
  /// 已持久化的纯 host 配置原样保留（向后兼容）。
  static String normalizeEndpoint(String endpoint) {
    var e = endpoint.trim();
    for (final scheme in ['https://', 'http://']) {
      if (e.toLowerCase().startsWith(scheme)) {
        e = e.substring(scheme.length);
        break;
      }
    }
    final slash = e.indexOf('/');
    if (slash >= 0) e = e.substring(0, slash);
    return e.trim();
  }

  /// 请求主机名：bucket.endpoint。
  String get host => '$bucket.$endpoint';

  Uri uriForKey(String key, {Map<String, String>? query}) {
    // key 不以 '/' 开头；路径分段需百分号编码，'/' 保留为分隔符。
    final encoded = key.split('/').map(Uri.encodeComponent).join('/');
    return Uri.https(host, '/$encoded', query);
  }

  /// 列举用根 URI（GET Bucket）。
  Uri listUri(Map<String, String> query) => Uri.https(host, '/', query);

  Map<String, dynamic> toConfigMap() => {
    'bucket': bucket,
    'endpoint': endpoint,
    'accessKeyId': accessKeyId,
  };

  static OssConfig fromConfigMap(Map<String, dynamic> m) => OssConfig(
    bucket: m['bucket'] as String,
    endpoint: m['endpoint'] as String,
    accessKeyId: m['accessKeyId'] as String,
  );
}
