import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sdisk/domain/transfer/transfer_error_kind.dart';

void main() {
  group('classifyTransferError 磁盘写满（P1-11）', () {
    test('ENOSPC（macOS/Linux errno 28）归类为 space', () {
      expect(
        classifyTransferError(
          const FileSystemException(
            '写入失败',
            '/tmp/a.bin',
            OSError('No space left on device', 28),
          ),
        ),
        TransferErrorKind.space,
      );
    });

    test('Windows ERROR_DISK_FULL（errno 112）归类为 space', () {
      expect(
        classifyTransferError(
          const FileSystemException(
            '写入失败',
            r'C:\a.bin',
            OSError('There is not enough space on the disk', 112),
          ),
        ),
        TransferErrorKind.space,
      );
    });

    test('无错误码但消息含 No space left 归类为 space', () {
      expect(
        classifyTransferError(
          const FileSystemException('No space left on device'),
        ),
        TransferErrorKind.space,
      );
    });

    test('其它文件系统错误不误判为 space', () {
      expect(
        classifyTransferError(
          const FileSystemException(
            '无法打开文件',
            '/tmp/a.bin',
            OSError('Permission denied', 13),
          ),
        ),
        isNot(TransferErrorKind.space),
      );
    });
  });

  test('请求超时归类为 network（R6 配套）', () {
    expect(
      classifyTransferError(TimeoutException('timed out')),
      TransferErrorKind.network,
    );
  });
}
