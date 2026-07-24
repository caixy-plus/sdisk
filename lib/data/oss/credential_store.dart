import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// AK secret 等敏感凭证的加密存储（DESIGN §11.3）。
/// macOS/iOS → Keychain；Android → EncryptedSharedPreferences。
/// 凭证不进 Disk.config、不写日志。
class CredentialStore {
  // macOS 调试构建无签名/无 keychain-access-groups  entitlement，
  // data-protection keychain 会抛 -34018；退回传统 keychain（DESIGN §11.3 语义不变）。
  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );

  static String _key(String diskId) => 'oss_secret_$diskId';

  Future<void> saveSecret(String diskId, String secret) =>
      _storage.write(key: _key(diskId), value: secret);

  Future<String?> readSecret(String diskId) => _storage.read(key: _key(diskId));

  Future<void> deleteSecret(String diskId) =>
      _storage.delete(key: _key(diskId));

  // LAN 访问令牌（DESIGN §3.4）。同样加密存储，不进配置。
  static String _lanKey(String diskId) => 'lan_token_$diskId';

  Future<void> saveLanToken(String diskId, String token) =>
      _storage.write(key: _lanKey(diskId), value: token);

  Future<String?> readLanToken(String diskId) =>
      _storage.read(key: _lanKey(diskId));

  Future<void> deleteLanToken(String diskId) =>
      _storage.delete(key: _lanKey(diskId));
}
