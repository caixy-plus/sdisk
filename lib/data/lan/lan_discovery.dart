import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'lan_protocol.dart';

/// 发现到的局域网共享设备。
class LanPeer {
  final String name;
  final String host;
  final int port;
  final bool needsAuth;
  LanPeer(this.name, this.host, this.port, this.needsAuth);
}

/// UDP 广播发现（DESIGN §3.4）。同子网内广播探测，收集共享设备应答。
/// mDNS 为后续目标；广播在同 Wi-Fi 下更稳、无额外平台依赖。
class LanDiscovery {
  /// 广播探测并在 [timeout] 内收集应答（按 host 去重，排除本机）。
  static Future<List<LanPeer>> discover({
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    final localIps = await _localIpv4Addresses();
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;

    final peers = <String, LanPeer>{};
    final done = Completer<List<LanPeer>>();

    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final dg = socket.receive();
      if (dg == null) return;
      final msg = utf8.decode(dg.data, allowMalformed: true);
      if (!msg.startsWith(LanProtocol.discoverReply)) return;
      try {
        final json =
            jsonDecode(msg.substring(LanProtocol.discoverReply.length)) as Map;
        peers[dg.address.address] = LanPeer(
          json['name'] as String? ?? dg.address.address,
          dg.address.address,
          json['port'] as int? ?? LanProtocol.httpPort,
          // 缺失或类型异常时按需要鉴权处理，避免旧发现包绕过连接码 UI。
          json['needsAuth'] is bool ? json['needsAuth'] as bool : true,
        );
      } catch (_) {}
    });

    final probe = utf8.encode(LanProtocol.discoverProbe);
    // 全局广播 + 各网卡子网广播，提升命中率
    final targets = <InternetAddress>{InternetAddress('255.255.255.255')};
    for (final addr in await _broadcastAddresses()) {
      targets.add(InternetAddress(addr));
    }
    for (final t in targets) {
      try {
        socket.send(probe, t, LanProtocol.discoveryPort);
      } catch (_) {}
    }

    Timer(timeout, () {
      socket.close();
      if (!done.isCompleted) {
        done.complete(
          peers.values.where((p) => !localIps.contains(p.host)).toList(),
        );
      }
    });
    return done.future;
  }

  /// 本机所有非回环 IPv4，用于发现列表排除自身。
  static Future<Set<String>> _localIpv4Addresses() async {
    final ifaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    return {
      for (final i in ifaces)
        for (final a in i.addresses) a.address,
    };
  }

  /// 由本机 IPv4 推导 /24 子网广播地址（x.y.z.255）。
  static Future<List<String>> _broadcastAddresses() async {
    final result = <String>[];
    final ifaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
    for (final i in ifaces) {
      for (final a in i.addresses) {
        final parts = a.address.split('.');
        if (parts.length == 4) {
          result.add('${parts[0]}.${parts[1]}.${parts[2]}.255');
        }
      }
    }
    return result;
  }
}
