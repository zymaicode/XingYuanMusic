import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/services/lin/luolin_source_bootstrap.dart';

void main() {
  test('默认禁用持续预热失败的内置源', () {
    expect(
      LuolinSourceBootstrap.kDefaultDisabledSources,
      containsAll(<String>[
        'builtin:helloworld',
        'builtin:sixyin',
        'builtin:flower',
      ]),
    );
  });
}
