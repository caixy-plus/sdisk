import 'package:flutter_test/flutter_test.dart';
import 'package:sdisk/data/lan/lan_server.dart';

void main() {
  group('LanServer.parseRange', () {
    test('正常区间原样返回', () {
      final r = LanServer.parseRange('bytes=10-19', 100)!;
      expect(r.start, 10);
      expect(r.end, 19);
    });

    test('start- 到文件末尾', () {
      final r = LanServer.parseRange('bytes=10-', 100)!;
      expect(r.start, 10);
      expect(r.end, 99);
    });

    test('-N 后缀范围取最后 N 字节', () {
      final r = LanServer.parseRange('bytes=-20', 100)!;
      expect(r.start, 80);
      expect(r.end, 99);
    });

    test('-N 超过文件长度时返回整个文件', () {
      final r = LanServer.parseRange('bytes=-200', 100)!;
      expect(r.start, 0);
      expect(r.end, 99);
    });

    test('end 越界 clamp 到文件末尾', () {
      final r = LanServer.parseRange('bytes=90-200', 100)!;
      expect(r.start, 90);
      expect(r.end, 99);
    });

    test('start 越界不可满足（416）', () {
      expect(LanServer.parseRange('bytes=100-200', 100), isNull);
      expect(LanServer.parseRange('bytes=100-', 100), isNull);
    });

    test('start > end 不可满足（416）', () {
      expect(LanServer.parseRange('bytes=20-10', 100), isNull);
    });

    test('非数字不可满足（416）', () {
      expect(LanServer.parseRange('bytes=abc-def', 100), isNull);
      expect(LanServer.parseRange('bytes=1.5-9', 100), isNull);
    });

    test('多区间不支持（416）', () {
      expect(LanServer.parseRange('bytes=0-1,3-4', 100), isNull);
    });

    test('空文件任何范围不可满足（416）', () {
      expect(LanServer.parseRange('bytes=0-', 0), isNull);
      expect(LanServer.parseRange('bytes=-1', 0), isNull);
    });

    test('非 bytes 单位或缺 dash 返回 null', () {
      expect(LanServer.parseRange('items=0-10', 100), isNull);
      expect(LanServer.parseRange('bytes=', 100), isNull);
      expect(LanServer.parseRange('bytes=10', 100), isNull);
    });
  });
}
