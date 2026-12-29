import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../../../core/core.dart';

/// Speaks turn instructions.
///
/// Lives in the rider app rather than in lib/core, because flutter_tts is a
/// rider-only dependency and core has to compile in both apps unchanged.
///
/// Mapbox returns each cue with the distance into the step at which it should
/// be said, so this is a matter of deciding when a cue has come due rather than
/// working out what to say.
///
/// Two rules keep it from becoming noise, and both exist because the obvious
/// implementation gets them wrong:
///
///   - **A cue is spoken once.** Progress along a step is not monotonic: a GPS
///     fix can jitter backwards a few metres, and without a guard the same
///     "turn left" is announced three times while the rider sits still.
///   - **A new step clears the history.** Otherwise a route with two identical
///     cues, which is common on a long road, says the second one silently.
class VoiceGuidance {
  VoiceGuidance({FlutterTts? engine}) : _tts = engine ?? FlutterTts();

  final FlutterTts _tts;

  bool _ready = false;
  bool _muted = false;
  int _stepIndex = -1;
  final Set<int> _spokenForStep = {};

  bool get isMuted => _muted;

  Future<void> init({String locale = 'en-GB'}) async {
    if (_ready) return;
    try {
      await _tts.setLanguage(locale);
      // Slightly slower than default: a direction heard once at speed, over
      // road noise, has to be understood first time.
      await _tts.setSpeechRate(0.48);
      await _tts.setVolume(1);
      await _tts.setPitch(1);
      _ready = true;
    } catch (error) {
      // A device with no speech engine must not take navigation down with it.
      if (kDebugMode) debugPrint('VoiceGuidance: unavailable: $error');
    }
  }

  Future<void> setMuted(bool muted) async {
    _muted = muted;
    if (muted) await stop();
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {
      // Nothing to stop.
    }
  }

  /// Call on every position update.
  ///
  /// [distanceToManoeuvre] counts down to the end of the current step, which is
  /// the same frame of reference Mapbox expresses its cues in.
  Future<void> onProgress({
    required int stepIndex,
    required RouteStep? step,
    required double distanceToManoeuvre,
  }) async {
    if (step == null) return;

    if (stepIndex != _stepIndex) {
      _stepIndex = stepIndex;
      _spokenForStep.clear();
    }
    if (_muted || !_ready) return;

    for (var i = 0; i < step.voiceCues.length; i++) {
      if (_spokenForStep.contains(i)) continue;
      final cue = step.voiceCues[i];
      if (distanceToManoeuvre > cue.distanceAlongStepMetres) continue;

      _spokenForStep.add(i);
      if (cue.announcement.isEmpty) continue;
      try {
        await _tts.speak(cue.announcement);
      } catch (error) {
        if (kDebugMode) debugPrint('VoiceGuidance: could not speak: $error');
      }
      // One cue per update. Saying two at once makes both unintelligible.
      return;
    }
  }

  /// Says something out of band, such as a reroute.
  Future<void> announce(String text) async {
    if (_muted || !_ready || text.isEmpty) return;
    try {
      await _tts.speak(text);
    } catch (_) {
      // Guidance is an aid; the line on the map is the instruction.
    }
  }

  Future<void> dispose() => stop();
}
