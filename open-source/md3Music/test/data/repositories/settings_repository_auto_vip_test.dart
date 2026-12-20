import 'package:flutter_test/flutter_test.dart';
import 'package:md3music/data/repositories/settings_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('自动领取 VIP 退避时间可持久化与清除', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final repo = SettingsRepository();
    expect(await repo.getAutoReceiveVipBackoffUntil(), isNull);

    final until = DateTime.utc(2026, 12, 21, 8, 30);
    await repo.setAutoReceiveVipBackoffUntil(until);
    final loaded = await repo.getAutoReceiveVipBackoffUntil();
    expect(loaded?.toUtc(), until);

    await repo.setAutoReceiveVipBackoffUntil(null);
    expect(await repo.getAutoReceiveVipBackoffUntil(), isNull);
  });
}
