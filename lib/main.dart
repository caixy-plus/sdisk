import 'package:flutter/material.dart';

import 'app.dart';
import 'core/di.dart';
import 'core/lan_debug.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await setupDi();
  await setupLanDebugAutomation();
  runApp(const SDiskApp());
}
