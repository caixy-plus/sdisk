import '../oss/credential_store.dart';

/// 蓝牙连接码的加密存储（R7，参照 LAN 令牌的存储方式：DESIGN §11.3）。
/// 复用 [CredentialStore] 的按盘令牌槽位，这样 DiskRegistry.remove 删盘时
/// 会连同连接码一并清除；连接码不进 Disk.config、不写日志。
class BleCredentials {
  final CredentialStore _store = CredentialStore();

  Future<void> saveAccessCode(String diskId, String code) =>
      _store.saveLanToken(diskId, code);

  Future<String?> readAccessCode(String diskId) => _store.readLanToken(diskId);

  Future<void> deleteAccessCode(String diskId) => _store.deleteLanToken(diskId);
}
