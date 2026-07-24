import 'package:flutter_test/flutter_test.dart';
import 'package:sdisk/core/transfer_guards.dart';
import 'package:sdisk/domain/disk/disk.dart';

void main() {
  group('cellularGuardApplies（P1-6 蜂窝策略适用范围）', () {
    test('任一端为 OSS 时应用「仅 Wi-Fi / 蜂窝确认」', () {
      expect(cellularGuardApplies(DiskType.oss, DiskType.local), isTrue);
      expect(cellularGuardApplies(DiskType.local, DiskType.oss), isTrue);
      expect(cellularGuardApplies(DiskType.oss, DiskType.oss), isTrue);
      expect(cellularGuardApplies(DiskType.lan, DiskType.oss), isTrue);
      expect(cellularGuardApplies(DiskType.oss, DiskType.bluetooth), isTrue);
    });

    test('本地 / LAN / 蓝牙互传为免流量传输，直接放行', () {
      expect(cellularGuardApplies(DiskType.local, DiskType.local), isFalse);
      expect(cellularGuardApplies(DiskType.local, DiskType.lan), isFalse);
      expect(cellularGuardApplies(DiskType.lan, DiskType.local), isFalse);
      expect(cellularGuardApplies(DiskType.lan, DiskType.lan), isFalse);
      expect(cellularGuardApplies(DiskType.lan, DiskType.bluetooth), isFalse);
      expect(cellularGuardApplies(DiskType.bluetooth, DiskType.local), isFalse);
      expect(
        cellularGuardApplies(DiskType.bluetooth, DiskType.bluetooth),
        isFalse,
      );
    });
  });
}
