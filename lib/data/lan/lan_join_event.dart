/// 局域网共享端：客户端首次鉴权成功接入时的事件。
class LanJoinEvent {
  final String clientHost;
  final DateTime at;

  const LanJoinEvent({required this.clientHost, required this.at});
}
