import 'package:flutter_test/flutter_test.dart';
import 'package:sdisk/data/oss/oss_config.dart';

void main() {
  group('OssConfig endpoint 规范化', () {
    test('纯 host 原样保留（向后兼容已持久化配置）', () {
      final c = OssConfig(
        bucket: 'b',
        endpoint: 'oss-cn-hangzhou.aliyuncs.com',
        accessKeyId: 'id',
      );
      expect(c.endpoint, 'oss-cn-hangzhou.aliyuncs.com');
      expect(c.host, 'b.oss-cn-hangzhou.aliyuncs.com');
    });

    test('剥离 https:// 前缀与尾部斜杠', () {
      final c = OssConfig(
        bucket: 'b',
        endpoint: 'https://oss-cn-hangzhou.aliyuncs.com/',
        accessKeyId: 'id',
      );
      expect(c.endpoint, 'oss-cn-hangzhou.aliyuncs.com');
    });

    test('剥离 http:// 前缀与粘贴进来的路径', () {
      final c = OssConfig(
        bucket: 'b',
        endpoint: 'http://oss-cn-shenzhen.aliyuncs.com/foo',
        accessKeyId: 'id',
      );
      expect(c.endpoint, 'oss-cn-shenzhen.aliyuncs.com');
    });

    test('去首尾空白', () {
      final c = OssConfig(
        bucket: 'b',
        endpoint: '  oss-cn-beijing.aliyuncs.com  ',
        accessKeyId: 'id',
      );
      expect(c.endpoint, 'oss-cn-beijing.aliyuncs.com');
    });

    test('fromConfigMap 同样经过规范化', () {
      final c = OssConfig.fromConfigMap({
        'bucket': 'b',
        'endpoint': ' https://oss-cn-qingdao.aliyuncs.com/ ',
        'accessKeyId': 'id',
      });
      expect(c.endpoint, 'oss-cn-qingdao.aliyuncs.com');
    });
  });
}
