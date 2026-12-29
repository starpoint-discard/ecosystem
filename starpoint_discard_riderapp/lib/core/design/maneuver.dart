import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../geo/geo_models.dart';

/// The arrow for a manoeuvre.
///
/// Mapbox describes a turn as a type plus a modifier, and the pair is what
/// picks the glyph: a `turn` with `left` and a `roundabout` with `left` are
/// different instructions and must not share an icon.
///
/// Anything unrecognised falls through to a straight arrow rather than an error
/// glyph. A rider glancing at the banner at speed is better served by a
/// plausible arrow and the written instruction underneath than by a question
/// mark.
IconData spdManeuverIcon(ManeuverType type, ManeuverModifier modifier) {
  switch (type) {
    case ManeuverType.depart:
      return Symbols.my_location;
    case ManeuverType.arrive:
      return Symbols.flag;
    case ManeuverType.roundabout:
      return switch (modifier) {
        ManeuverModifier.left ||
        ManeuverModifier.sharpLeft ||
        ManeuverModifier.slightLeft => Symbols.roundabout_left,
        _ => Symbols.roundabout_right,
      };
    case ManeuverType.merge:
      return switch (modifier) {
        ManeuverModifier.left ||
        ManeuverModifier.slightLeft ||
        ManeuverModifier.sharpLeft => Symbols.merge,
        _ => Symbols.merge,
      };
    case ManeuverType.fork:
      return switch (modifier) {
        ManeuverModifier.left ||
        ManeuverModifier.slightLeft ||
        ManeuverModifier.sharpLeft => Symbols.fork_left,
        _ => Symbols.fork_right,
      };
    case ManeuverType.ramp:
      return switch (modifier) {
        ManeuverModifier.left ||
        ManeuverModifier.slightLeft ||
        ManeuverModifier.sharpLeft => Symbols.ramp_left,
        _ => Symbols.ramp_right,
      };
    case ManeuverType.turn:
    case ManeuverType.straight:
      return switch (modifier) {
        ManeuverModifier.left => Symbols.turn_left,
        ManeuverModifier.right => Symbols.turn_right,
        ManeuverModifier.slightLeft => Symbols.turn_slight_left,
        ManeuverModifier.slightRight => Symbols.turn_slight_right,
        ManeuverModifier.sharpLeft => Symbols.turn_sharp_left,
        ManeuverModifier.sharpRight => Symbols.turn_sharp_right,
        ManeuverModifier.uTurn => Symbols.u_turn_left,
        _ => Symbols.straight,
      };
  }
}

/// Distance phrased the way a direction is spoken.
///
/// Metres to the nearest ten below a kilometre, because "in 237 metres" is a
/// precision nobody can act on and reads as fussy at speed.
String spdManeuverDistance(double metres) {
  if (metres < 20) return 'Now';
  if (metres < 1000) return 'In ${(metres / 10).round() * 10} m';
  return 'In ${(metres / 1000).toStringAsFixed(1)} km';
}
