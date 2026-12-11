// 一次性工具：把图标四角的白底换成唱片主色（flood fill，只填「圆盘外部」）。
//
// 为什么不用 PowerShell/.NET：Windows 上 System.Drawing 在 .NET 10 被拆成
// System.Private.Windows.GdiPlus/Core 等多个程序集，内联编译缺引用跑不起来；
// 而 `image` 包本来就是本项目的直接依赖，纯 Dart 跑一遍最省事。
//
// 用法：dart run tool/fix_icon.dart <输入.png> <输出.png> [尺寸]
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln('用法: dart run tool/fix_icon.dart <in.png> <out.png> [size]');
    exit(2);
  }
  final inPath = args[0];
  final outPath = args[1];
  final size = args.length > 2 ? int.parse(args[2]) : 768;

  final bytes = File(inPath).readAsBytesSync();
  final src = img.decodePng(bytes);
  if (src == null) {
    stderr.writeln('无法解码: $inPath');
    exit(1);
  }

  // 先缩放到目标尺寸，再在目标尺寸上做 flood fill（少处理一半像素）。
  final out = img.copyResize(
    src,
    width: size,
    height: size,
    interpolation: img.Interpolation.cubic,
  );

  // 取「圆盘边缘」的一点当填充色：圆心上方 12% 高度处通常落在圆盘内。
  final probe = out.getPixel((size * 0.5).round(), (size * 0.12).round());
  final fr = probe.r.toInt();
  final fg = probe.g.toInt();
  final fb = probe.b.toInt();
  stdout.writeln('填充色: RGB($fr, $fg, $fb)');

  const threshold = 238;
  final visited = Uint8List(size * size);
  final queue = <int>[0, size - 1, size * (size - 1), size * size - 1];
  for (final q in queue) {
    visited[q] = 1;
  }
  var filled = 0;
  var head = 0;
  while (head < queue.length) {
    final idx = queue[head++];
    final x = idx % size;
    final y = idx ~/ size;
    final p = out.getPixel(x, y);
    if (!(p.r >= threshold && p.g >= threshold && p.b >= threshold)) continue;
    out.setPixelRgb(x, y, fr, fg, fb);
    filled++;
    void visit(int n) {
      if (visited[n] == 1) return;
      visited[n] = 1;
      queue.add(n);
    }

    if (x > 0) visit(idx - 1);
    if (x < size - 1) visit(idx + 1);
    if (y > 0) visit(idx - size);
    if (y < size - 1) visit(idx + size);
  }

  File(outPath).writeAsBytesSync(img.encodePng(out, level: 9));
  stdout.writeln('已填充 $filled 像素（占 ${(filled * 100 / (size * size)).toStringAsFixed(1)}%）');
  stdout.writeln('输出: $outPath');
}
