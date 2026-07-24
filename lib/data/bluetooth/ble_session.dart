import 'ble_client.dart';

/// 当前 BLE 连接会话（进程内单例，DESIGN §3.5）。
class BleSession {
  final BleClient client = BleClient();

  String? diskId;
  String? remoteId;
  String? deviceName;
  int? rssi;

  bool get connected => client.isConnected && diskId != null;

  bool matchesDisk(String id) => connected && diskId == id;

  Future<bool> connectTo(String remoteId, {String? accessCode}) async {
    final ok = await client.connect(remoteId, accessCode: accessCode);
    if (!ok) {
      disconnect();
      return false;
    }
    this.remoteId = remoteId;
    return true;
  }

  void bind({
    required String diskId,
    required String remoteId,
    required String deviceName,
    int? rssi,
  }) {
    this.diskId = diskId;
    this.remoteId = remoteId;
    this.deviceName = deviceName;
    this.rssi = rssi;
  }

  Future<void> disconnect() async {
    await client.disconnect();
    diskId = null;
    remoteId = null;
    deviceName = null;
    rssi = null;
  }
}
