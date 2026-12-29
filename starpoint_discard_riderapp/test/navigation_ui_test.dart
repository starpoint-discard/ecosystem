import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:latlong2/latlong.dart';
import 'package:mocktail/mocktail.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';
import 'package:starpoint_discard_riderapp/features/navigation/data/voice_guidance.dart';

class _FakeTts extends Mock implements FlutterTts {}

RouteStep _step({List<VoiceCue> cues = const []}) => RouteStep(
  instruction: 'Turn left',
  distanceMetres: 120,
  duration: const Duration(seconds: 30),
  location: const LatLng(5.556, -0.1969),
  voiceCues: cues,
);

void main() {
  group('manoeuvre icons', () {
    test('a turn and a roundabout are never the same glyph', () {
      // Both arrive with modifier "left" and mean entirely different things.
      expect(
        spdManeuverIcon(ManeuverType.turn, ManeuverModifier.left),
        isNot(spdManeuverIcon(ManeuverType.roundabout, ManeuverModifier.left)),
      );
    });

    test('left and right are distinguished', () {
      expect(
        spdManeuverIcon(ManeuverType.turn, ManeuverModifier.left),
        isNot(spdManeuverIcon(ManeuverType.turn, ManeuverModifier.right)),
      );
      expect(
        spdManeuverIcon(ManeuverType.fork, ManeuverModifier.slightLeft),
        isNot(spdManeuverIcon(ManeuverType.fork, ManeuverModifier.slightRight)),
      );
    });

    test('an unrecognised pair still returns a usable arrow', () {
      // The parser maps anything it does not know to straight/none, and the
      // banner must render a plausible arrow rather than an error glyph.
      expect(
        spdManeuverIcon(ManeuverType.straight, ManeuverModifier.none),
        isNotNull,
      );
    });
  });

  group('manoeuvre distance', () {
    test('reads as an instruction, not a measurement', () {
      expect(spdManeuverDistance(5), 'Now');
      expect(spdManeuverDistance(19), 'Now');
      // Nobody can act on "in 237 metres".
      expect(spdManeuverDistance(237), 'In 240 m');
      expect(spdManeuverDistance(980), 'In 980 m');
      expect(spdManeuverDistance(1500), 'In 1.5 km');
    });
  });

  group('VoiceGuidance', () {
    late _FakeTts tts;
    late VoiceGuidance voice;

    setUp(() async {
      tts = _FakeTts();
      when(() => tts.setLanguage(any())).thenAnswer((_) async => 1);
      when(() => tts.setSpeechRate(any())).thenAnswer((_) async => 1);
      when(() => tts.setVolume(any())).thenAnswer((_) async => 1);
      when(() => tts.setPitch(any())).thenAnswer((_) async => 1);
      when(() => tts.speak(any())).thenAnswer((_) async => 1);
      when(() => tts.stop()).thenAnswer((_) async => 1);
      voice = VoiceGuidance(engine: tts);
      await voice.init();
    });

    test('speaks a cue once, however many fixes arrive', () async {
      final step = _step(
        cues: const [
          VoiceCue(distanceAlongStepMetres: 100, announcement: 'Turn left'),
        ],
      );

      // Progress is not monotonic: a GPS fix can jitter backwards a few metres,
      // and without a guard the same instruction is repeated while the rider
      // sits still at a light.
      for (final remaining in [90.0, 95.0, 80.0, 85.0]) {
        await voice.onProgress(
          stepIndex: 0,
          step: step,
          distanceToManoeuvre: remaining,
        );
      }
      verify(() => tts.speak('Turn left')).called(1);
    });

    test('does not speak before the cue is due', () async {
      final step = _step(
        cues: const [
          VoiceCue(distanceAlongStepMetres: 100, announcement: 'Turn left'),
        ],
      );
      await voice.onProgress(
        stepIndex: 0,
        step: step,
        distanceToManoeuvre: 400,
      );
      verifyNever(() => tts.speak(any()));
    });

    test('a new step can repeat an identical instruction', () async {
      // Two identical cues on a long road would otherwise be silent the second
      // time, because the first was already marked as spoken.
      const cue = VoiceCue(
        distanceAlongStepMetres: 100,
        announcement: 'Continue straight',
      );
      await voice.onProgress(
        stepIndex: 0,
        step: _step(cues: const [cue]),
        distanceToManoeuvre: 50,
      );
      await voice.onProgress(
        stepIndex: 1,
        step: _step(cues: const [cue]),
        distanceToManoeuvre: 50,
      );
      verify(() => tts.speak('Continue straight')).called(2);
    });

    test('muting silences it and stops anything in flight', () async {
      await voice.setMuted(true);
      verify(() => tts.stop()).called(1);

      await voice.onProgress(
        stepIndex: 0,
        step: _step(
          cues: const [
            VoiceCue(distanceAlongStepMetres: 100, announcement: 'Turn left'),
          ],
        ),
        distanceToManoeuvre: 10,
      );
      verifyNever(() => tts.speak(any()));
      expect(voice.isMuted, isTrue);
    });

    test(
      'a device with no speech engine does not take navigation down',
      () async {
        final broken = _FakeTts();
        when(() => broken.setLanguage(any())).thenThrow(Exception('no engine'));
        when(() => broken.stop()).thenAnswer((_) async => 1);

        final fragile = VoiceGuidance(engine: broken);
        await fragile.init();
        // Still callable, simply silent.
        await fragile.onProgress(
          stepIndex: 0,
          step: _step(
            cues: const [
              VoiceCue(distanceAlongStepMetres: 100, announcement: 'Turn left'),
            ],
          ),
          distanceToManoeuvre: 10,
        );
        await fragile.announce('Getting a new route.');
      },
    );
  });
}
