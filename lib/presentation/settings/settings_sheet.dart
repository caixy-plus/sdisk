import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../domain/settings/home_layout_mode.dart';
import '../theme/app_theme.dart';
import '../theme/dimens.dart';
import '../widgets/section_label.dart';
import '../../core/network_status.dart';
import 'settings_cubit.dart';

Future<void> showSettingsSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => BlocProvider.value(
      value: context.read<SettingsCubit>(),
      child: const _SettingsSheet(),
    ),
  );
}

class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet();

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  PackageInfo? _info;

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    final info = await PackageInfo.fromPlatform();
    if (mounted) setState(() => _info = info);
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    final maxHeight = MediaQuery.of(context).size.height * 0.85;
    // 设计稿底部弹层：卡片底 + 顶部圆角 + 限高（留出遮罩，点外可收起）。
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppDimens.radiusSheet),
          ),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: BlocBuilder<SettingsCubit, SettingsState>(
              builder: (context, state) {
                return Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + bottom),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // 拖把由 bottomSheetTheme 的 showDragHandle 统一提供，不再自绘。
                      Row(
                        children: [
                          Text(
                            '设置',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 20),
                            tooltip: '关闭',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _sectionTitle(context, '外观'),
                      const SizedBox(height: 10),
                      _themeModeRow(context, state),
                      const SizedBox(height: AppDimens.sp4),
                      _homeLayoutRow(context, state),
                      const SizedBox(height: AppDimens.sp4),
                      _sectionTitle(context, '主题色'),
                      const SizedBox(height: 10),
                      _colorPresets(context, state),
                      const SizedBox(height: AppDimens.sp6),
                      const SectionLabel('传输偏好'),
                      const SizedBox(height: AppDimens.sp3),
                      _transferPrefs(context, state),
                      const SizedBox(height: AppDimens.sp6),
                      _sectionTitle(context, '关于'),
                      const SizedBox(height: 10),
                      _aboutCard(context, state),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// 设计稿扁平容器：细描边、无阴影无高光（替代玻璃卡）。
  Widget _flatCard({required Widget child, EdgeInsetsGeometry? padding}) {
    return Container(
      padding: padding ?? const EdgeInsets.all(AppDimens.sp3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppDimens.radiusSmall),
        border: Border.all(
          color: Theme.of(context).colorScheme.outline.withValues(alpha: .6),
        ),
      ),
      child: child,
    );
  }

  Widget _sectionTitle(BuildContext context, String title) => Text(
    title,
    style: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.4,
      color: context.mutedInkColor,
    ),
  );

  Widget _homeLayoutRow(BuildContext context, SettingsState state) {
    return _flatCard(
      padding: const EdgeInsets.all(AppDimens.sp2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '首页布局',
            style: TextStyle(fontSize: 12, color: context.mutedInkColor),
          ),
          const SizedBox(height: AppDimens.sp2),
          SegmentedButton<HomeLayoutMode>(
            segments: const [
              ButtonSegment(
                value: HomeLayoutMode.classic,
                label: Text('经典'),
                icon: Icon(Icons.view_sidebar_outlined, size: 16),
              ),
              ButtonSegment(
                value: HomeLayoutMode.shores,
                label: Text('两岸'),
                icon: Icon(Icons.water_outlined, size: 16),
              ),
            ],
            selected: {state.homeLayout},
            onSelectionChanged: (s) =>
                context.read<SettingsCubit>().setHomeLayout(s.first),
          ),
          const SizedBox(height: AppDimens.sp1),
          Text(
            '宽屏（>1024）生效；「两岸」为盘坞 + 传输河 + 传输坞布局',
            style: TextStyle(fontSize: 10, color: context.mutedInkColor),
          ),
        ],
      ),
    );
  }

  Widget _themeModeRow(BuildContext context, SettingsState state) {
    return _flatCard(
      padding: const EdgeInsets.all(6),
      child: Row(
        children: [
          for (final (mode, label) in [
            (ThemeMode.light, '浅色'),
            (ThemeMode.dark, '深色'),
            (ThemeMode.system, '跟随系统'),
          ])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    backgroundColor: state.themeMode == mode
                        ? context.brandColor.withValues(alpha: .18)
                        : Colors.transparent,
                    foregroundColor: state.themeMode == mode
                        ? context.brandColor
                        : context.mutedInkColor,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: state.themeMode == mode
                          ? BorderSide(
                              color: context.brandColor.withValues(alpha: .45),
                            )
                          : BorderSide.none,
                    ),
                  ),
                  onPressed: () =>
                      context.read<SettingsCubit>().setThemeMode(mode),
                  child: Text(label, style: const TextStyle(fontSize: 12)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _colorPresets(BuildContext context, SettingsState state) {
    return _flatCard(
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final preset in kThemePresets)
            _colorChip(
              context,
              color: preset.color,
              label: preset.name,
              selected: state.seedColor.toARGB32() == preset.color.toARGB32(),
              onTap: () =>
                  context.read<SettingsCubit>().setSeedColor(preset.color),
            ),
          _colorChip(
            context,
            color: state.seedColor,
            label: '自定义',
            selected: !kThemePresets.any(
              (p) => p.color.toARGB32() == state.seedColor.toARGB32(),
            ),
            icon: Icons.palette_outlined,
            onTap: () => _pickCustomColor(context, state.seedColor),
          ),
        ],
      ),
    );
  }

  Widget _colorChip(
    BuildContext context, {
    required Color color,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        width: 72,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? context.brandColor
                : Theme.of(context).colorScheme.outline.withValues(alpha: .5),
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: .6),
                  width: 1.5,
                ),
              ),
              child: icon != null
                  ? Icon(icon, size: 14, color: Colors.white)
                  : null,
            ),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 10)),
          ],
        ),
      ),
    );
  }

  Future<void> _pickCustomColor(BuildContext context, Color current) async {
    var r = (current.r * 255).round();
    var g = (current.g * 255).round();
    var b = (current.b * 255).round();
    final picked = await showDialog<Color>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('自定义主题色'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 48,
                decoration: BoxDecoration(
                  color: Color.fromARGB(255, r, g, b),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              const SizedBox(height: 16),
              _slider(
                '红',
                r / 255,
                (v) => setLocal(() => r = (v * 255).round()),
              ),
              _slider(
                '绿',
                g / 255,
                (v) => setLocal(() => g = (v * 255).round()),
              ),
              _slider(
                '蓝',
                b / 255,
                (v) => setLocal(() => b = (v * 255).round()),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, Color.fromARGB(255, r, g, b)),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
    if (picked != null && context.mounted) {
      await context.read<SettingsCubit>().setSeedColor(picked);
    }
  }

  Widget _slider(String label, double value, ValueChanged<double> onChanged) {
    return Row(
      children: [
        SizedBox(
          width: 24,
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
        Expanded(
          child: Slider(value: value.clamp(0, 1), onChanged: onChanged),
        ),
      ],
    );
  }

  Widget _transferPrefs(BuildContext context, SettingsState state) {
    final mobile = isMobileTransferPlatform;
    final cubit = context.read<SettingsCubit>();
    return _flatCard(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.sp3,
        vertical: AppDimens.sp1,
      ),
      child: Column(
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('仅 Wi-Fi 传输'),
            subtitle: Text(
              mobile ? '避免蜂窝流量与 OSS 下行费用' : '仅 Android / iOS 生效',
              style: TextStyle(fontSize: 11, color: context.mutedInkColor),
            ),
            value: mobile ? state.wifiOnlyTransfer : false,
            onChanged: mobile ? (v) => cubit.setWifiOnlyTransfer(v) : null,
          ),
          const Divider(height: 1),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('移动网络前确认'),
            subtitle: Text(
              mobile ? '走流量前弹窗提示预估用量' : '仅 Android / iOS 生效',
              style: TextStyle(fontSize: 11, color: context.mutedInkColor),
            ),
            value: mobile ? state.confirmOnCellular : false,
            onChanged: mobile ? (v) => cubit.setConfirmOnCellular(v) : null,
          ),
        ],
      ),
    );
  }

  Widget _aboutCard(BuildContext context, SettingsState state) {
    final version = _info?.version ?? '…';
    final build = _info?.buildNumber ?? '…';
    return _flatCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      context.brandColor,
                      AppColors.gold.withValues(alpha: .85),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.swap_horiz_rounded,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '闪传 SDisk',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      '多源存储统一管理客户端',
                      style: TextStyle(
                        fontSize: 11,
                        color: context.mutedInkColor,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _aboutRow('版本', '$version ($build)'),
          const SizedBox(height: 12),
          FilledButton.tonalIcon(
            icon: state.checkingUpdate
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.system_update_rounded, size: 18),
            label: Text(state.checkingUpdate ? '检查中…' : '检查更新'),
            onPressed: state.checkingUpdate || _info == null
                ? null
                : () => context.read<SettingsCubit>().checkForUpdate(version),
          ),
          if (state.updateMessage != null) ...[
            const SizedBox(height: 10),
            Text(
              state.updateMessage!,
              style: TextStyle(
                fontSize: 12,
                color: state.hasUpdate == true
                    ? context.brandColor
                    : context.mutedInkColor,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _aboutRow(String label, String value) => Row(
    children: [
      SizedBox(
        width: 48,
        child: Text(
          label,
          style: TextStyle(fontSize: 12, color: context.mutedInkColor),
        ),
      ),
      Expanded(
        child: Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
      ),
    ],
  );
}
