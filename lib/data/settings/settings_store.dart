import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/atomic_file.dart';
import '../../domain/settings/home_layout_mode.dart';

/// 用户偏好：主题 + 传输策略 + 首页布局 + 快捷送最近目标（NEW_UI P2-5）。
class AppSettings {
  final ThemeMode themeMode;
  final int seedColorValue;
  final bool wifiOnlyTransfer;
  final bool confirmOnCellular;
  final HomeLayoutMode homeLayout;
  final String? leftShoreDiskId;
  final String? rightShoreDiskId;
  final List<String> recentSendTargets;
  final String? lastQuickSendDiskId;
  final int lastQuickSendItemCount;

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.seedColorValue = 0xFFF5731A,
    this.wifiOnlyTransfer = false,
    this.confirmOnCellular = true,
    this.homeLayout = HomeLayoutMode.classic,
    this.leftShoreDiskId,
    this.rightShoreDiskId,
    this.recentSendTargets = const [],
    this.lastQuickSendDiskId,
    this.lastQuickSendItemCount = 0,
  });

  AppSettings copyWith({
    ThemeMode? themeMode,
    int? seedColorValue,
    bool? wifiOnlyTransfer,
    bool? confirmOnCellular,
    HomeLayoutMode? homeLayout,
    String? leftShoreDiskId,
    String? rightShoreDiskId,
    List<String>? recentSendTargets,
    String? lastQuickSendDiskId,
    int? lastQuickSendItemCount,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    seedColorValue: seedColorValue ?? this.seedColorValue,
    wifiOnlyTransfer: wifiOnlyTransfer ?? this.wifiOnlyTransfer,
    confirmOnCellular: confirmOnCellular ?? this.confirmOnCellular,
    homeLayout: homeLayout ?? this.homeLayout,
    leftShoreDiskId: leftShoreDiskId ?? this.leftShoreDiskId,
    rightShoreDiskId: rightShoreDiskId ?? this.rightShoreDiskId,
    recentSendTargets: recentSendTargets ?? this.recentSendTargets,
    lastQuickSendDiskId: lastQuickSendDiskId ?? this.lastQuickSendDiskId,
    lastQuickSendItemCount:
        lastQuickSendItemCount ?? this.lastQuickSendItemCount,
  );
}

class SettingsStore {
  File? _file;

  Future<File> _ensureFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    _file = File(p.join(dir.path, 'settings.json'));
    return _file!;
  }

  Future<AppSettings> load() async {
    final f = await _ensureFile();
    if (!await f.exists()) return const AppSettings();
    try {
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final recent = m['recentSendTargets'];
      return AppSettings(
        themeMode: _parseMode(m['themeMode'] as String?),
        seedColorValue: m['seedColor'] as int? ?? 0xFFF5731A,
        wifiOnlyTransfer: m['wifiOnlyTransfer'] as bool? ?? false,
        confirmOnCellular: m['confirmOnCellular'] as bool? ?? true,
        homeLayout: _parseLayout(m['homeLayout'] as String?),
        leftShoreDiskId: m['leftShoreDiskId'] as String?,
        rightShoreDiskId: m['rightShoreDiskId'] as String?,
        recentSendTargets: recent is List
            ? recent.map((e) => e.toString()).toList()
            : const [],
        lastQuickSendDiskId: m['lastQuickSendDiskId'] as String?,
        lastQuickSendItemCount: m['lastQuickSendItemCount'] as int? ?? 0,
      );
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> save(AppSettings settings) async {
    final f = await _ensureFile();
    await writeStringAtomically(
      f,
      jsonEncode({
        'themeMode': settings.themeMode.name,
        'seedColor': settings.seedColorValue,
        'wifiOnlyTransfer': settings.wifiOnlyTransfer,
        'confirmOnCellular': settings.confirmOnCellular,
        'homeLayout': settings.homeLayout.name,
        if (settings.leftShoreDiskId != null)
          'leftShoreDiskId': settings.leftShoreDiskId,
        if (settings.rightShoreDiskId != null)
          'rightShoreDiskId': settings.rightShoreDiskId,
        'recentSendTargets': settings.recentSendTargets,
        if (settings.lastQuickSendDiskId != null)
          'lastQuickSendDiskId': settings.lastQuickSendDiskId,
        'lastQuickSendItemCount': settings.lastQuickSendItemCount,
      }),
    );
  }

  /// 记录快捷送最近目标（去重，保留最近 3 个）。
  Future<AppSettings> recordRecentSend(String diskId, int itemCount) async {
    final current = await load();
    final next = [
      diskId,
      ...current.recentSendTargets.where((id) => id != diskId),
    ].take(3).toList();
    final updated = current.copyWith(
      recentSendTargets: next,
      lastQuickSendDiskId: diskId,
      lastQuickSendItemCount: itemCount,
    );
    await save(updated);
    return updated;
  }

  ThemeMode _parseMode(String? raw) => ThemeMode.values.firstWhere(
    (m) => m.name == raw,
    orElse: () => ThemeMode.system,
  );

  HomeLayoutMode _parseLayout(String? raw) => HomeLayoutMode.values.firstWhere(
    (m) => m.name == raw,
    orElse: () => HomeLayoutMode.classic,
  );
}
