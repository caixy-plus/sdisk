import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sdisk/data/oss/oss_client.dart';
import 'package:sdisk/data/oss/oss_config.dart';

void main() {
  test('copyObject 对 copy-source 的对象名逐段 URL 编码（P0-2）', () async {
    String? copySource;
    final mock = MockClient((request) async {
      copySource = request.headers['x-oss-copy-source'];
      return http.Response('', 200);
    });
    final client = OssClient(
      OssConfig(
        bucket: 'bucket',
        endpoint: 'oss-cn-hangzhou.aliyuncs.com',
        accessKeyId: 'id',
      ),
      'secret',
      client: mock,
    );

    await client.copyObject('目录/中文 文件.txt', '目录/renamed.txt');

    // '/' 分隔保留，各段分别编码；非 ASCII 不得原样出现在头值中。
    final expected = '目录/中文 文件.txt'
        .split('/')
        .map(Uri.encodeComponent)
        .join('/');
    expect(copySource, '/bucket/$expected');
    expect(copySource, isNot(contains('目')));
    expect(copySource, contains('%20'));
  });

  test('putObjectStream 校验响应 ETag 与内容 MD5（改进 9）', () async {
    final data = 'hello sdisk'.codeUnits;
    final goodEtag = '"${md5.convert(data)}"';
    var call = 0;
    final mock = MockClient((request) async {
      return http.Response(
        '',
        200,
        headers: {'etag': call++ == 0 ? goodEtag : '"deadbeef"'},
      );
    });
    final client = OssClient(
      OssConfig(
        bucket: 'bucket',
        endpoint: 'oss-cn-hangzhou.aliyuncs.com',
        accessKeyId: 'id',
      ),
      'secret',
      client: mock,
    );

    // ETag 与内容 MD5 一致：正常完成。
    await client.putObjectStream('a.txt', Stream.value(data), data.length);

    // 不一致：抛 OssException。
    await expectLater(
      client.putObjectStream('a.txt', Stream.value(data), data.length),
      throwsA(isA<OssException>()),
    );
  });
}
