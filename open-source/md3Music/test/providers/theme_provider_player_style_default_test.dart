import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/providers/theme_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('fresh install defaults to Apple Music player style', () async {
    SharedPreferences.setMockInitialValues({});
    final tp = ThemeProvider();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(tp.useAmStylePlayer, isTrue);
  });

  test('explicitly stored non-Apple style is preserved', () async {
    SharedPreferences.setMockInitialValues({'use_am_style_player': false});
    final tp = ThemeProvider();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(tp.useAmStylePlayer, isFalse);
  });
}
