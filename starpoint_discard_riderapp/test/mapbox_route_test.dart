import 'package:flutter_test/flutter_test.dart';
import 'package:starpoint_discard_riderapp/core/core.dart';

/// Covers parsing a Mapbox Directions response.
///
/// The fixture mirrors the shape of a real `driving-traffic` response for an
/// Accra route, confirmed against the live API: polyline6 geometry, per step
/// manoeuvres with a type and modifier, banner instructions with a primary and
/// sub line, voice instructions carrying both plain and SSML text, and a
/// congestion annotation per geometry segment.
///
/// Every one of those fields is optional in the API. The parser has to degrade
/// rather than throw when one is absent, which is what most of these assertions
/// are about.
void main() {
  Map<String, dynamic> response({
    Object? durationTypical = 1469.6,
    List<String>? congestion = const ['low', 'unknown', 'moderate'],
    bool withBanner = true,
    bool withVoice = true,
    String code = 'Ok',
  }) => {
    'code': code,
    'routes': [
      {
        // Two points, so the decoded line has one segment per congestion entry
        // in the trimmed fixture.
        'geometry': 'q`fmKudgmEnKwD',
        'distance': 16184.82,
        'duration': 1600.0,
        if (durationTypical != null) 'duration_typical': durationTypical,
        'legs': [
          {
            if (congestion != null) 'annotation': {'congestion': congestion},
            'steps': [
              {
                'distance': 24.523,
                'duration': 8.4,
                'name': 'Eletu Odibo Street',
                'maneuver': {
                  'location': [-0.1969, 5.556],
                  'type': 'depart',
                  'modifier': 'left',
                  'instruction': 'Drive southeast.',
                },
                if (withBanner)
                  'bannerInstructions': [
                    {
                      'distanceAlongGeometry': 24.523,
                      'primary': {'text': 'Turn left', 'type': 'turn'},
                      'sub': {'text': 'Eletu Odibo Street'},
                    },
                  ],
                if (withVoice)
                  'voiceInstructions': [
                    {
                      'distanceAlongGeometry': 24.523,
                      'announcement': 'Drive southeast. Then turn left.',
                      'ssmlAnnouncement':
                          '<speak><prosody rate="1.08">Drive southeast.'
                          '</prosody></speak>',
                    },
                  ],
              },
              {
                'distance': 300.0,
                'duration': 60.0,
                'name': '',
                'maneuver': {
                  'location': [-0.19, 5.56],
                  'type': 'roundabout',
                  'modifier': 'slight right',
                  'instruction': 'Take the roundabout.',
                  'exit': 2,
                },
              },
            ],
          },
        ],
      },
    ],
  };

  group('parseMapboxRoute', () {
    test('reads geometry, distance and duration', () {
      final route = parseMapboxRoute(response()).valueOrNull!;
      expect(route.isEmpty, isFalse);
      expect(route.distanceMetres, closeTo(16184.82, 0.01));
      expect(route.duration, const Duration(seconds: 1600));
      // The geometry is kept verbatim so the customer's screen decodes exactly
      // what the ETA was computed from.
      expect(route.encodedGeometry, 'q`fmKudgmEnKwD');
      expect(route.geometryPrecision, 6);
    });

    test('reads manoeuvres, so the banner can pick an arrow', () {
      final route = parseMapboxRoute(response()).valueOrNull!;
      expect(route.steps, hasLength(2));

      final first = route.steps.first;
      expect(first.maneuverType, ManeuverType.depart);
      expect(first.maneuverModifier, ManeuverModifier.left);
      expect(first.instruction, 'Drive southeast.');
      expect(first.roadName, 'Eletu Odibo Street');

      final second = route.steps.last;
      expect(second.maneuverType, ManeuverType.roundabout);
      expect(second.maneuverModifier, ManeuverModifier.slightRight);
      expect(second.exitNumber, 2);
      // An empty name is not a road name.
      expect(second.roadName, isNull);
    });

    test('reads banner text and falls back to the instruction without it', () {
      final withBanner = parseMapboxRoute(response()).valueOrNull!;
      expect(withBanner.steps.first.bannerPrimary, 'Turn left');
      expect(withBanner.steps.first.bannerSub, 'Eletu Odibo Street');
      expect(withBanner.steps.first.bannerText, 'Turn left');

      final without = parseMapboxRoute(
        response(withBanner: false),
      ).valueOrNull!;
      expect(without.steps.first.bannerPrimary, isNull);
      // The banner still has something to show, which is the point.
      expect(without.steps.first.bannerText, 'Drive southeast.');
    });

    test('takes the plain announcement, not the SSML one', () {
      final route = parseMapboxRoute(response()).valueOrNull!;
      final cues = route.steps.first.voiceCues;
      expect(cues, hasLength(1));
      expect(cues.first.announcement, 'Drive southeast. Then turn left.');
      // SSML carries prosody tags that a device engine reads out literally.
      expect(cues.first.announcement, isNot(contains('prosody')));
      expect(cues.first.distanceAlongStepMetres, closeTo(24.523, 0.001));

      final silent = parseMapboxRoute(response(withVoice: false)).valueOrNull!;
      expect(silent.steps.first.voiceCues, isEmpty);
    });

    test('reads congestion and reports whether any of it is real', () {
      final route = parseMapboxRoute(response()).valueOrNull!;
      expect(route.congestion, [
        CongestionLevel.low,
        CongestionLevel.unknown,
        CongestionLevel.moderate,
      ]);
      expect(route.hasCongestionData, isTrue);

      // Accra returns long runs of "unknown", and a route made entirely of it
      // must not be drawn as though every segment were measured and clear.
      final blank = parseMapboxRoute(
        response(congestion: const ['unknown', 'unknown']),
      ).valueOrNull!;
      expect(blank.hasCongestionData, isFalse);

      final none = parseMapboxRoute(response(congestion: null)).valueOrNull!;
      expect(none.congestion, isEmpty);
      expect(none.hasCongestionData, isFalse);
    });

    test('computes the delay against the typical duration', () {
      // 1600s now against 1469.6s typically is a little over two minutes lost.
      final route = parseMapboxRoute(response()).valueOrNull!;
      expect(route.typicalDuration, const Duration(seconds: 1470));
      expect(route.delay, const Duration(seconds: 130));

      // Faster than usual is not a negative delay, it is no delay.
      final quick = parseMapboxRoute(
        response(durationTypical: 2000),
      ).valueOrNull!;
      expect(quick.delay, Duration.zero);

      // Without a typical duration there is nothing to compare against, and
      // claiming zero delay would be a guess presented as a fact.
      final unknown = parseMapboxRoute(
        response(durationTypical: null),
      ).valueOrNull!;
      expect(unknown.typicalDuration, isNull);
      expect(unknown.delay, isNull);
    });

    test('an unroutable response is a failure, not an empty route', () {
      final result = parseMapboxRoute(response(code: 'NoRoute'));
      expect(result.isOk, isFalse);
      expect(result.failureOrNull!.kind, FailureKind.notFound);

      final empty = parseMapboxRoute({'code': 'Ok', 'routes': <Object>[]});
      expect(empty.isOk, isFalse);
    });

    test('an unrecognised manoeuvre degrades instead of throwing', () {
      final json = response();
      final step =
          ((json['routes'] as List).first as Map)['legs'][0]['steps'][0]
              as Map<String, dynamic>;
      (step['maneuver'] as Map<String, dynamic>)['type'] = 'teleport';
      (step['maneuver'] as Map<String, dynamic>)['modifier'] = 'sideways';

      final route = parseMapboxRoute(json).valueOrNull!;
      expect(route.steps.first.maneuverType, ManeuverType.straight);
      expect(route.steps.first.maneuverModifier, ManeuverModifier.none);
    });
  });
}
