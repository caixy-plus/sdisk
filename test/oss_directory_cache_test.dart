import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sdisk/data/oss/oss_client.dart';
import 'package:sdisk/data/oss/oss_config.dart';
import 'package:sdisk/data/oss/oss_disk_repository.dart';
import 'package:sdisk/domain/disk/disk.dart';

void main() {
  test(
    'OSS directory metadata is cached until explicitly invalidated',
    () async {
      var listRequests = 0;
      var headRequests = 0;
      final httpClient = MockClient((request) async {
        if (request.method == 'HEAD') {
          headRequests++;
          return http.Response(
            '',
            200,
            headers: {
              'last-modified': 'Mon, 30 Jun 2025 08:00:00 GMT',
              'content-length': '0',
            },
          );
        }
        listRequests++;
        return http.Response(_directoryListing, 200);
      });
      final config = OssConfig(
        bucket: 'example-bucket',
        endpoint: 'oss-cn-hangzhou.aliyuncs.com',
        accessKeyId: 'test-id',
      );
      final disk = Disk(
        id: 'oss-test',
        type: DiskType.oss,
        nickname: 'test',
        config: config.toConfigMap(),
      );
      final repo = OssDiskRepository(
        disk,
        OssClient(config, 'test-secret', client: httpClient),
      );

      final first = await repo.list('/');
      final second = await repo.list('/');

      expect(first.entries.single.name, 'folder');
      expect(first.entries.single.mtimeUtc, DateTime.utc(2025, 6, 30, 8));
      expect(identical(first, second), isTrue);
      expect(listRequests, 1);
      expect(headRequests, 1);

      repo.invalidateCache('/');
      await repo.list('/');
      expect(listRequests, 2);
      expect(headRequests, 2);
    },
  );
}

const _directoryListing = '''
<?xml version="1.0" encoding="UTF-8"?>
<ListBucketResult>
  <Name>example-bucket</Name>
  <Prefix></Prefix>
  <Marker></Marker>
  <MaxKeys>200</MaxKeys>
  <Delimiter>/</Delimiter>
  <IsTruncated>false</IsTruncated>
  <CommonPrefixes><Prefix>folder/</Prefix></CommonPrefixes>
</ListBucketResult>
''';
