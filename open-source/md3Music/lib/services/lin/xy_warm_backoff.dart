// [XY] Local startup policy. Never modify the user's disabled set.
import 'package:shared_preferences/shared_preferences.dart';

class XyWarmBackoff {
  XyWarmBackoff(this.prefs);
  final SharedPreferences prefs;
  static const watched = {'builtin:flower', 'builtin:sixyin'};
  static const cooldown = Duration(hours: 6);
  String _key(String id) => 'xy_warm_v1_$id';

  bool cooling(String id, DateTime now) {
    if (!watched.contains(id)) return false;
    final stamp = prefs.getInt(_key(id));
    if (stamp == null || stamp <= 0) return false;
    final age = now.millisecondsSinceEpoch - stamp;
    return age >= 0 && age < cooldown.inMilliseconds;
  }

  Future<void> record(String id, bool success, DateTime now) async {
    if (!watched.contains(id)) return;
    try {
      final key = _key(id);
      if (success) {
        if (prefs.containsKey(key)) await prefs.remove(key);
      } else {
        // -1 is a single failure. A second failure starts the cooldown.
        await prefs.setInt(
          key,
          prefs.containsKey(key) ? now.millisecondsSinceEpoch : -1,
        );
      }
    } catch (_) {
      // Storage failure must not turn a successful script load into a failure.
    }
  }
}
