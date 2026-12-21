import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/modules/update/update_download_controller.dart';

void main() {
  test('总大小未知时准备阶段给出连接提示，收到字节后显示已下载量', () {
    expect(
      formatUpdateProgress(received: 0, total: 0, speedBytesPerSec: 0),
      '正在连接下载线路…',
    );
    final text = formatUpdateProgress(
      received: 12 * 1024 * 1024,
      total: 0,
      speedBytesPerSec: 1024 * 1024,
    );
    expect(text, contains('已下载 12.0 MB'));
    expect(text, contains('1.00 MB/s'));
    expect(text, isNot(contains('准备中')));
  });

  test('总大小已知时保留总进度与剩余时间', () {
    final text = formatUpdateProgress(
      received: 28 * 1024 * 1024,
      total: 57 * 1024 * 1024,
      speedBytesPerSec: 1024 * 1024,
      eta: ' · 剩余 29 秒',
    );
    expect(text, contains('28.0 / 57.0 MB'));
    expect(text, contains('1.00 MB/s'));
    expect(text, contains('剩余 29 秒'));
  });
}
