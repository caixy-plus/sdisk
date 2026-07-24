import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sdisk/data/settings/settings_store.dart';
import 'package:sdisk/presentation/settings/settings_cubit.dart';
import 'package:sdisk/presentation/settings/settings_sheet.dart';
import 'package:sdisk/presentation/theme/app_theme.dart';

void _mockPackageInfo() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/package_info'),
        (call) async => {
          'appName': '闪传 SDisk',
          'packageName': 'com.sdisk.sdisk',
          'version': '0.1.0',
          'buildNumber': '1',
          'buildSignature': '',
        },
      );
}

Future<void> _openSettings(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: buildLightTheme(),
      home: BlocProvider.value(
        value: SettingsCubit(SettingsStore()),
        child: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => showSettingsSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  _mockPackageInfo();

  testWidgets('设置弹层限高，点击遮罩可收起', (tester) async {
    await _openSettings(tester);
    expect(find.text('设置'), findsOneWidget);

    // 弹层不得铺满全屏（顶部必须留出遮罩区）。测试窗口默认 800x600。
    final top = tester.getTopLeft(find.byType(BottomSheet)).dy;
    expect(top, greaterThan(0.0));

    await tester.tapAt(const Offset(400, 8));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsNothing);
  });

  testWidgets('设置弹层右上角关闭按钮可收起', (tester) async {
    await _openSettings(tester);
    expect(find.text('设置'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsNothing);
  });
}
