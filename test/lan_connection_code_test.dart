import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sdisk/data/disk/disk_registry.dart';

void main() {
  test('LAN registry rejects an empty connection code before networking', () {
    final registry = DiskRegistry();

    expect(
      () => registry.addLanDisk('peer', '127.0.0.1', 49110, ''),
      throwsA(
        isA<HttpException>().having(
          (error) => error.message,
          'message',
          contains('访问令牌'),
        ),
      ),
    );
  });
}
