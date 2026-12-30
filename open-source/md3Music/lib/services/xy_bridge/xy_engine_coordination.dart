// [XY] Coordinate engines without speculatively contacting the remote engine.
import '../lin/xy_source_race.dart';

class XyEngineCoordination {
  static const delay = Duration(milliseconds: 2200);

  static Future<T?> resolve<T extends Object>({
    required Future<T?> Function(bool Function() closed) primary,
    required Future<T?> Function() fallback,
    required bool hedge,
    required bool enabled,
    void Function(String winner, bool backupStarted)? report,
  }) async {
    if (!hedge || !enabled) {
      T? first;
      try {
        first = await primary(() => false);
      } catch (_) {
        if (!enabled) rethrow;
      }
      if (first != null || !enabled) return first;
      return fallback();
    }
    final race = XySourceRace<T>();
    final result = await race.run(
      primary: const ['lin'],
      backup: const ['yundu'],
      delay: delay,
      budget: const Duration(seconds: 30),
      attempt: (engine) =>
          engine == 'lin' ? primary(() => race.closed) : fallback(),
    );
    final winner = race.attempts.entries.where(
      (e) => e.value.state == XyAttemptState.winner,
    );
    report?.call(
      winner.isEmpty ? 'none' : winner.first.key,
      race.backupStarted,
    );
    return result;
  }

  static bool sameTrack(
    String name,
    String artist,
    int? duration,
    String otherName,
    String otherArtist,
    int otherDuration,
  ) {
    String norm(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[\s\-_()（）\[\]【】]'), '');
    String artists(String s) => norm(s).replaceAll(RegExp(r'[&、,，/+]'), '|');
    if (norm(name).isEmpty || norm(name) != norm(otherName)) return false;
    if (artists(artist).isNotEmpty && artists(artist) != artists(otherArtist)) {
      return false;
    }
    return duration == null ||
        duration <= 0 ||
        otherDuration <= 0 ||
        (duration - otherDuration).abs() <= 2;
  }
}
