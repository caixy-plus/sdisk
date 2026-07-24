import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sdisk/data/lan/lan_server.dart';

void main() {
  group('LanAuthGuard（R8 令牌防爆破）', () {
    test('连续失败 10 次后锁定 60s，期间正确令牌同样拒绝', () {
      final guard = LanAuthGuard();
      final t0 = DateTime(2026);
      for (var i = 0; i < 9; i++) {
        expect(guard.verify('1.1.1.1', false, at: t0), isFalse);
      }
      // 未达阈值：正确令牌放行（同时清零计数）。
      expect(guard.verify('1.1.1.1', true, at: t0), isTrue);
      for (var i = 0; i < 10; i++) {
        expect(guard.verify('1.1.1.1', false, at: t0), isFalse);
      }
      // 锁定期间：正确令牌也一律 403。
      expect(
        guard.verify('1.1.1.1', true, at: t0.add(const Duration(seconds: 30))),
        isFalse,
      );
      // 锁定期满后解锁。
      expect(
        guard.verify('1.1.1.1', true, at: t0.add(const Duration(seconds: 61))),
        isTrue,
      );
    });

    test('成功验证清零连续失败计数', () {
      final guard = LanAuthGuard();
      final t0 = DateTime(2026);
      for (var i = 0; i < 9; i++) {
        guard.verify('2.2.2.2', false, at: t0);
      }
      expect(guard.verify('2.2.2.2', true, at: t0), isTrue); // 清零
      for (var i = 0; i < 9; i++) {
        expect(guard.verify('2.2.2.2', false, at: t0), isFalse);
      }
      // 重新计数仅 9 次，未锁定：正确令牌放行。
      expect(guard.verify('2.2.2.2', true, at: t0), isTrue);
    });

    test('锁定按 IP 隔离，不影响其它客户端', () {
      final guard = LanAuthGuard();
      final t0 = DateTime(2026);
      for (var i = 0; i < 10; i++) {
        guard.verify('3.3.3.3', false, at: t0);
      }
      expect(guard.verify('3.3.3.3', true, at: t0), isFalse);
      expect(guard.verify('4.4.4.4', true, at: t0), isTrue);
    });
  });

  group('LanServer.resolveWithinRoot（R9 符号链接越界）', () {
    test('指向共享根外的符号链接被拒绝，根内路径放行', () async {
      final tmp = await Directory.systemTemp.createTemp('sdisk_r9_');
      try {
        final root = Directory(p.join(tmp.path, 'root'));
        await root.create();
        // 系统临时目录自身可能经符号链接（macOS /var → /private/var）：
        // 与服务端一致，先解析共享根的真实路径再比对。
        final realRoot = await root.resolveSymbolicLinks();

        final outside = File(p.join(tmp.path, 'secret.txt'));
        await outside.writeAsString('top-secret');
        final leak = Link(p.join(root.path, 'leak.txt'));
        await leak.create(outside.path);
        // 词法上位于 root 内，纯词法校验会通过……
        expect(p.isWithin(root.path, leak.path), isTrue);
        // ……但真实路径越界：拒绝。
        await expectLater(
          LanServer.resolveWithinRoot(realRoot, leak.path),
          throwsA(isA<FileSystemException>()),
        );

        // 根内普通文件放行，返回真实路径。
        final inside = File(p.join(root.path, 'ok.txt'));
        await inside.writeAsString('ok');
        expect(
          await LanServer.resolveWithinRoot(realRoot, inside.path),
          await inside.resolveSymbolicLinks(),
        );

        // 指向根内位置的符号链接未越界：放行。
        final alias = Link(p.join(root.path, 'alias.txt'));
        await alias.create(inside.path);
        final real = await LanServer.resolveWithinRoot(realRoot, alias.path);
        expect(p.isWithin(realRoot, real), isTrue);
      } finally {
        await tmp.delete(recursive: true);
      }
    });
  });
}
