// 局域网发现探测脚本：从 Mac 向子网广播 SDISK_DISCOVER_V1，收集应答。
// 用法: dart run scripts/lan_probe.dart <子网广播地址>
// 广播地址取自任一参与设备 `adb shell ip -4 addr` 输出中 inet 行的 brd 字段
// （见 AGENTS.md「Android ADB run/debug automation」），不要固化到脚本里。
import 'dart:convert';
import 'dart:io';

const probe = 'SDISK_DISCOVER_V1';
const replyPrefix = 'SDISK_HELLO_V1:';
const discoveryPort = 49111;

Future<void> main(List<String> args) async {
  if (args.isEmpty || args.first.isEmpty) {
    stderr.writeln('用法: dart run scripts/lan_probe.dart <子网广播地址>');
    stderr.writeln('广播地址取自 `ip -4 addr` 输出 inet 行的 brd 字段。');
    exit(64); // EX_USAGE
  }
  final broadcast = args.first;
  stdout.writeln('广播探测 → $broadcast:$discoveryPort …');

  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  socket.broadcastEnabled = true;

  final peers = <String, Map<String, dynamic>>{};

  socket.listen((event) {
    if (event != RawSocketEvent.read) return;
    final dg = socket.receive();
    if (dg == null) return;
    final msg = utf8.decode(dg.data, allowMalformed: true);
    if (!msg.startsWith(replyPrefix)) return;
    try {
      final json =
          jsonDecode(msg.substring(replyPrefix.length)) as Map<String, dynamic>;
      peers[dg.address.address] = {
        'host': dg.address.address,
        'name': json['name'],
        'port': json['port'],
        'needsAuth': json['needsAuth'],
      };
      stdout.writeln('  ✓ 发现 ${json['name']} @ ${dg.address.address}:${json['port']}');
    } catch (_) {}
  });

  socket.send(utf8.encode(probe), InternetAddress(broadcast), discoveryPort);
  socket.send(
    utf8.encode(probe),
    InternetAddress('255.255.255.255'),
    discoveryPort,
  );

  await Future.delayed(const Duration(milliseconds: 2000));
  socket.close();

  if (peers.isEmpty) {
    stdout.writeln('未发现设备。请确认对方已点「开始共享」。');
    exit(1);
  }
  stdout.writeln('\n共 ${peers.length} 台设备。');
}
