import 'package:get_it/get_it.dart';

import '../data/bluetooth/ble_host.dart';
import '../data/disk/disk_registry.dart';
import '../data/lan/lan_server.dart';
import '../data/settings/settings_store.dart';
import '../data/stats/transfer_stats_store.dart';
import '../domain/transfer/transfer_manager.dart';

/// 依赖注入容器（DESIGN §8.1）。Data 层单例在此注册。
final getIt = GetIt.instance;

Future<void> setupDi() async {
  final registry = DiskRegistry();
  await registry.bootstrap();
  getIt.registerSingleton<DiskRegistry>(registry);
  getIt.registerSingleton<TransferManager>(TransferManager(registry));
  getIt.registerSingleton<LanServer>(LanServer());
  getIt.registerSingleton<BleHost>(BleHost());
  getIt.registerSingleton<SettingsStore>(SettingsStore());
  getIt.registerSingleton<TransferStatsStore>(TransferStatsStore());
}
