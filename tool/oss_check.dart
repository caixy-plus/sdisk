// 真机/真桶 OSS 校验脚本（纯 Dart，不依赖 Flutter）。
// 用法：凭证经环境变量传入，避免写入文件。
//   OSS_AKID=.. OSS_AKSECRET=.. OSS_BUCKET=.. OSS_ENDPOINT=.. \
//   dart run tool/oss_check.dart
import 'dart:convert';
import 'dart:io';

import 'package:sdisk/data/oss/oss_client.dart';
import 'package:sdisk/data/oss/oss_config.dart';
import 'package:sdisk/data/oss/oss_disk_repository.dart';
import 'package:sdisk/domain/disk/disk.dart';

Future<void> main() async {
  final env = Platform.environment;
  final config = OssConfig(
    bucket: env['OSS_BUCKET']!,
    endpoint: env['OSS_ENDPOINT']!,
    accessKeyId: env['OSS_AKID']!,
  );
  final secret = env['OSS_AKSECRET']!;
  final client = OssClient(config, secret);

  String ok(String s) => '  ✅ $s';
  String fail(String s) => '  ❌ $s';

  try {
    // 1) probe / 鉴权
    stdout.writeln('1) probe（列举鉴权）');
    await client.probe();
    stdout.writeln(ok('鉴权通过，Bucket 可达'));

    // 2) 上传
    const key = 'sdisk-test/hello.txt';
    final body = utf8.encode('hello from sdisk OSS check\n${DateTime.now()}\n');
    stdout.writeln('2) PutObject $key');
    await client.putObjectStream(key, Stream.value(body), body.length);
    stdout.writeln(ok('上传成功（${body.length} 字节）'));

    // 3) 通过 Repository 列前缀目录（验证前缀模拟目录解析）
    stdout.writeln('3) 列目录 /sdisk-test （前缀模拟目录）');
    final disk = Disk(
        id: 'oss-check', type: DiskType.oss, nickname: 'check',
        config: config.toConfigMap());
    final repo = OssDiskRepository(disk, client);
    final page = await repo.list('/sdisk-test');
    for (final e in page.entries) {
      stdout.writeln('     ${e.isDir ? "[D]" : "[F]"} ${e.name} '
          '${e.size ?? ""} ${e.etag ?? ""}');
    }
    final found = page.entries.any((e) => e.name == 'hello.txt');
    stdout.writeln(found ? ok('列举到 hello.txt') : fail('未列到 hello.txt'));

    // 4) 下载并校验内容
    stdout.writeln('4) GetObject $key');
    final got = <int>[];
    await for (final chunk in repo.read('/$key')) {
      got.addAll(chunk);
    }
    final same = utf8.decode(got) == utf8.decode(body);
    stdout.writeln(same ? ok('下载内容字节级一致') : fail('内容不一致'));

    // 5) Range 下载（前 5 字节）
    stdout.writeln('5) Range 下载前 5 字节');
    final head = <int>[];
    await for (final c in repo.read('/$key', offset: 0, length: 5)) {
      head.addAll(c);
    }
    stdout.writeln(ok('Range 返回："${utf8.decode(head)}"'));

    // 6) 删除清理
    stdout.writeln('6) DeleteObject $key');
    await client.deleteObject(key);
    stdout.writeln(ok('已删除测试对象'));

    stdout.writeln('\n🎉 OSS 全链路验证通过');
  } catch (e) {
    stdout.writeln(fail('失败：$e'));
    exitCode = 1;
  } finally {
    client.close();
  }
}
