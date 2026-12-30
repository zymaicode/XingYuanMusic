# Run from any directory after flutter pub get. Pass -Flutter for a local SDK.
param([string]$Flutter = 'flutter')
$ErrorActionPreference = 'Stop'
$cases = @(
    'test/services/xy_coordination_test.dart'
    'test/services/xy_source_race_test.dart'
    'test/providers/playback_progress_gate_test.dart'
    'test/widgets/playback_status_feedback_test.dart'
    'test/services/xy_playback_evidence_test.dart'
    'test/services/kugou_quality_chain_test.dart'
    'test/services/lyric_candidate_ranker_test.dart'
    'test/services/musicdl_ranking_test.dart'
    'test/services/soda_source_test.dart'
    'test/services/player_provider_audio_ready_test.dart'
    'test/services/player_provider_crossfade_activity_test.dart'
    'test/providers/playlist_prefetch_ticket_test.dart'
    'test/services/player_provider_cold_start_quality_test.dart'
    'test/services/player_provider_request_race_test.dart'
    'test/services/player_provider_stream_buffering_test.dart'
    'test/services/musicdl_bridge_test.dart'
    'test/services/musicdl_native_engine_test.dart'
)
Push-Location (Join-Path $PSScriptRoot '../../open-source/md3Music')
try {
    & $Flutter test --no-pub --reporter expanded @cases
    if ($LASTEXITCODE -ne 0) { throw "Playback tests failed ($LASTEXITCODE)" }
} finally {
    Pop-Location
}
