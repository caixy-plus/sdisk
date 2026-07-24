import 'dart:convert';

import 'package:http/http.dart' as http;

/// 版本检查结果。
class UpdateCheckResult {
  final bool hasUpdate;
  final String? latestVersion;
  final String? releaseUrl;
  final String message;

  const UpdateCheckResult({
    required this.hasUpdate,
    this.latestVersion,
    this.releaseUrl,
    required this.message,
  });
}

/// 从 GitHub Releases 或自定义 JSON 检测更新。
///
/// JSON 格式：`{"version":"1.0.1","url":"https://..."}`
class UpdateChecker {
  /// 留空则跳过远程检查。可改为项目 Release API 地址。
  static const String manifestUrl = String.fromEnvironment('SDISK_UPDATE_URL');

  static Future<UpdateCheckResult> check(String currentVersion) async {
    final url = manifestUrl;
    if (url.isEmpty) {
      return const UpdateCheckResult(
        hasUpdate: false,
        message: '尚未配置更新源，无法检查新版本。',
      );
    }
    try {
      final resp = await http
          .get(
            Uri.parse(url),
            headers: {
              'Accept': 'application/json',
              // GitHub API 拒绝无 UA 的请求（403）；自建 JSON 源带 UA 亦无害（P1-13）。
              'User-Agent': 'sdisk-update-checker',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) {
        return UpdateCheckResult(
          hasUpdate: false,
          message: '检查失败（HTTP ${resp.statusCode}）',
        );
      }
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      String? latest;
      String? pageUrl;
      if (body.containsKey('tag_name')) {
        latest = (body['tag_name'] as String?)?.replaceFirst(RegExp(r'^v'), '');
        pageUrl = body['html_url'] as String?;
      } else {
        latest = body['version'] as String?;
        pageUrl = body['url'] as String?;
      }
      if (latest == null || latest.isEmpty) {
        return const UpdateCheckResult(hasUpdate: false, message: '无法解析远程版本信息');
      }
      // 版本号无法解析时必须区分「无法比较」与「已是最新」（P1-13）：
      // 误报已最新会让用户错过真实更新。
      final remote = _SemanticVersion.parse(latest);
      final local = _SemanticVersion.parse(currentVersion);
      if (remote == null || local == null) {
        return UpdateCheckResult(
          hasUpdate: false,
          latestVersion: latest,
          releaseUrl: pageUrl,
          message: '版本号无法解析，无法比较（远程 $latest / 当前 $currentVersion）',
        );
      }
      final newer = remote.compareTo(local) > 0;
      return UpdateCheckResult(
        hasUpdate: newer,
        latestVersion: latest,
        releaseUrl: pageUrl,
        message: newer ? '发现新版本 $latest' : '已是最新版本',
      );
    } catch (e) {
      return UpdateCheckResult(hasUpdate: false, message: '检查失败：$e');
    }
  }
}

class _SemanticVersion implements Comparable<_SemanticVersion> {
  final int major;
  final int minor;
  final int patch;
  final List<String> prerelease;

  const _SemanticVersion(this.major, this.minor, this.patch, this.prerelease);

  static _SemanticVersion? parse(String raw) {
    final match = RegExp(
      r'^v?(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$',
    ).firstMatch(raw.trim());
    if (match == null) return null;
    return _SemanticVersion(
      int.parse(match.group(1)!),
      int.parse(match.group(2)!),
      int.parse(match.group(3)!),
      match.group(4)?.split('.') ?? const [],
    );
  }

  @override
  int compareTo(_SemanticVersion other) {
    for (final pair in [
      (major, other.major),
      (minor, other.minor),
      (patch, other.patch),
    ]) {
      if (pair.$1 != pair.$2) return pair.$1.compareTo(pair.$2);
    }
    if (prerelease.isEmpty) return other.prerelease.isEmpty ? 0 : 1;
    if (other.prerelease.isEmpty) return -1;
    final count = prerelease.length > other.prerelease.length
        ? prerelease.length
        : other.prerelease.length;
    for (var i = 0; i < count; i++) {
      if (i >= prerelease.length) return -1;
      if (i >= other.prerelease.length) return 1;
      final a = prerelease[i];
      final b = other.prerelease[i];
      final ai = int.tryParse(a);
      final bi = int.tryParse(b);
      final comparison = ai != null && bi != null
          ? ai.compareTo(bi)
          : ai != null
          ? -1
          : bi != null
          ? 1
          : a.compareTo(b);
      if (comparison != 0) return comparison;
    }
    return 0;
  }
}
