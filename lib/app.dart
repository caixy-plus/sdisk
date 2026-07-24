import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';

import 'core/di.dart';
import 'data/settings/settings_store.dart';
import 'presentation/settings/settings_cubit.dart';
import 'presentation/shell/app_shell.dart';
import 'presentation/theme/app_theme.dart';

class SDiskApp extends StatefulWidget {
  const SDiskApp({super.key});

  @override
  State<SDiskApp> createState() => _SDiskAppState();
}

class _SDiskAppState extends State<SDiskApp> {
  late final SettingsCubit _settingsCubit;

  @override
  void initState() {
    super.initState();
    _settingsCubit = SettingsCubit(getIt<SettingsStore>())..load();
    _enableHighRefreshRate();
  }

  @override
  void dispose() {
    _settingsCubit.close();
    super.dispose();
  }

  Future<void> _enableHighRefreshRate() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await FlutterDisplayMode.setHighRefreshRate();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider.value(
      value: _settingsCubit,
      child: BlocBuilder<SettingsCubit, SettingsState>(
        builder: (context, settings) {
          return MaterialApp(
            title: '闪传 SDisk',
            debugShowCheckedModeBanner: false,
            theme: buildLightTheme(settings.seedColor),
            darkTheme: buildDarkTheme(settings.seedColor),
            themeMode: settings.themeMode,
            home: const AppShell(),
          );
        },
      ),
    );
  }
}
