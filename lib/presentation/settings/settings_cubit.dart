import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/update_checker.dart';
import '../../domain/settings/home_layout_mode.dart';
import '../../data/settings/settings_store.dart';
import '../theme/app_theme.dart';

class SettingsState {
  final ThemeMode themeMode;
  final Color seedColor;
  final bool wifiOnlyTransfer;
  final bool confirmOnCellular;
  final HomeLayoutMode homeLayout;
  final String? leftShoreDiskId;
  final String? rightShoreDiskId;
  final List<String> recentSendTargets;
  final String? lastQuickSendDiskId;
  final int lastQuickSendItemCount;
  final bool checkingUpdate;
  final String? updateMessage;
  final bool? hasUpdate;
  final String? latestVersion;
  final String? releaseUrl;

  const SettingsState({
    this.themeMode = ThemeMode.system,
    this.seedColor = AppColors.orange,
    this.wifiOnlyTransfer = false,
    this.confirmOnCellular = true,
    this.homeLayout = HomeLayoutMode.classic,
    this.leftShoreDiskId,
    this.rightShoreDiskId,
    this.recentSendTargets = const [],
    this.lastQuickSendDiskId,
    this.lastQuickSendItemCount = 0,
    this.checkingUpdate = false,
    this.updateMessage,
    this.hasUpdate,
    this.latestVersion,
    this.releaseUrl,
  });

  SettingsState copyWith({
    ThemeMode? themeMode,
    Color? seedColor,
    bool? wifiOnlyTransfer,
    bool? confirmOnCellular,
    HomeLayoutMode? homeLayout,
    String? leftShoreDiskId,
    String? rightShoreDiskId,
    List<String>? recentSendTargets,
    String? lastQuickSendDiskId,
    int? lastQuickSendItemCount,
    bool? checkingUpdate,
    String? updateMessage,
    bool? hasUpdate,
    String? latestVersion,
    String? releaseUrl,
    bool clearUpdate = false,
    bool clearLeftShoreDiskId = false,
    bool clearRightShoreDiskId = false,
  }) => SettingsState(
    themeMode: themeMode ?? this.themeMode,
    seedColor: seedColor ?? this.seedColor,
    wifiOnlyTransfer: wifiOnlyTransfer ?? this.wifiOnlyTransfer,
    confirmOnCellular: confirmOnCellular ?? this.confirmOnCellular,
    homeLayout: homeLayout ?? this.homeLayout,
    leftShoreDiskId: clearLeftShoreDiskId
        ? null
        : (leftShoreDiskId ?? this.leftShoreDiskId),
    rightShoreDiskId: clearRightShoreDiskId
        ? null
        : (rightShoreDiskId ?? this.rightShoreDiskId),
    recentSendTargets: recentSendTargets ?? this.recentSendTargets,
    lastQuickSendDiskId: lastQuickSendDiskId ?? this.lastQuickSendDiskId,
    lastQuickSendItemCount:
        lastQuickSendItemCount ?? this.lastQuickSendItemCount,
    checkingUpdate: checkingUpdate ?? this.checkingUpdate,
    updateMessage: clearUpdate ? null : (updateMessage ?? this.updateMessage),
    hasUpdate: clearUpdate ? null : (hasUpdate ?? this.hasUpdate),
    latestVersion: clearUpdate ? null : (latestVersion ?? this.latestVersion),
    releaseUrl: clearUpdate ? null : (releaseUrl ?? this.releaseUrl),
  );
}

class SettingsCubit extends Cubit<SettingsState> {
  SettingsCubit(this._store) : super(const SettingsState());

  final SettingsStore _store;

  Future<void> load() async {
    final s = await _store.load();
    emit(
      state.copyWith(
        themeMode: s.themeMode,
        seedColor: Color(s.seedColorValue),
        wifiOnlyTransfer: s.wifiOnlyTransfer,
        confirmOnCellular: s.confirmOnCellular,
        homeLayout: s.homeLayout,
        leftShoreDiskId: s.leftShoreDiskId,
        rightShoreDiskId: s.rightShoreDiskId,
        recentSendTargets: s.recentSendTargets,
        lastQuickSendDiskId: s.lastQuickSendDiskId,
        lastQuickSendItemCount: s.lastQuickSendItemCount,
      ),
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    emit(state.copyWith(themeMode: mode));
    await _persist();
  }

  Future<void> setSeedColor(Color color) async {
    emit(state.copyWith(seedColor: color));
    await _persist();
  }

  Future<void> setWifiOnlyTransfer(bool value) async {
    emit(state.copyWith(wifiOnlyTransfer: value));
    await _persist();
  }

  Future<void> setConfirmOnCellular(bool value) async {
    emit(state.copyWith(confirmOnCellular: value));
    await _persist();
  }

  Future<void> setHomeLayout(HomeLayoutMode mode) async {
    emit(state.copyWith(homeLayout: mode));
    await _persist();
  }

  Future<void> setShoreDiskIds({
    String? leftShoreDiskId,
    String? rightShoreDiskId,
  }) async {
    emit(
      state.copyWith(
        leftShoreDiskId: leftShoreDiskId,
        rightShoreDiskId: rightShoreDiskId,
      ),
    );
    await _persist();
  }

  /// 盘被移除后清理命中的岸盘设置（R18），由 ShoresPage 回退到可用盘。
  Future<void> clearShoreDiskId(String diskId) async {
    final hitLeft = state.leftShoreDiskId == diskId;
    final hitRight = state.rightShoreDiskId == diskId;
    if (!hitLeft && !hitRight) return;
    emit(
      state.copyWith(
        clearLeftShoreDiskId: hitLeft,
        clearRightShoreDiskId: hitRight,
      ),
    );
    await _persist();
  }

  Future<void> recordRecentSend(String diskId, int itemCount) async {
    final updated = await _store.recordRecentSend(diskId, itemCount);
    emit(
      state.copyWith(
        recentSendTargets: updated.recentSendTargets,
        lastQuickSendDiskId: updated.lastQuickSendDiskId,
        lastQuickSendItemCount: updated.lastQuickSendItemCount,
      ),
    );
  }

  Future<void> _persist() async {
    await _store.save(
      AppSettings(
        themeMode: state.themeMode,
        seedColorValue: state.seedColor.toARGB32(),
        wifiOnlyTransfer: state.wifiOnlyTransfer,
        confirmOnCellular: state.confirmOnCellular,
        homeLayout: state.homeLayout,
        leftShoreDiskId: state.leftShoreDiskId,
        rightShoreDiskId: state.rightShoreDiskId,
        recentSendTargets: state.recentSendTargets,
        lastQuickSendDiskId: state.lastQuickSendDiskId,
        lastQuickSendItemCount: state.lastQuickSendItemCount,
      ),
    );
  }

  Future<void> checkForUpdate(String currentVersion) async {
    emit(state.copyWith(checkingUpdate: true, clearUpdate: true));
    final result = await UpdateChecker.check(currentVersion);
    emit(
      state.copyWith(
        checkingUpdate: false,
        updateMessage: result.message,
        hasUpdate: result.hasUpdate,
        latestVersion: result.latestVersion,
        releaseUrl: result.releaseUrl,
      ),
    );
  }
}
