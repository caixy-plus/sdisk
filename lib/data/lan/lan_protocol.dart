/// 局域网共享协议常量（DESIGN §3.4）。
///
/// 第一版用 HTTP + 访问令牌（"够用就行"），TLS/TOFU 后续再加。
/// 服务发现用 UDP 广播（同子网稳、无额外平台依赖），mDNS 为后续目标。
class LanProtocol {
  /// HTTP 文件服务默认端口。
  static const int httpPort = 49110;

  /// UDP 发现端口（广播探测/应答）。
  static const int discoveryPort = 49111;

  /// 访问令牌请求头。
  static const String tokenHeader = 'x-sdisk-token';

  /// 发现探测报文（客户端广播）。
  static const String discoverProbe = 'SDISK_DISCOVER_V1';

  /// 发现应答前缀，后接 JSON：{name, port, needsAuth}。
  static const String discoverReply = 'SDISK_HELLO_V1:';

  // HTTP 路径
  static const String pList = '/list'; // GET ?path=
  static const String pFile = '/file'; // GET/PUT/DELETE ?path=
  static const String pMkdir = '/mkdir'; // POST ?path=
  static const String pRename = '/rename'; // POST ?from=&to=
  static const String pPing = '/ping'; // GET 连通性
}
