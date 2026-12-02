/// The input level: the bar and the auto-stop (voice design section 3).
library;

import 'dart:math' as math;

const kLevelInterval = Duration(milliseconds: 100);

/// A recorder that reports its level in dB; without it there is no auto-stop.
abstract interface class LevelSource {
  Stream<double> levels();
}

/// The browser reports its loudest frequency bin and a phone the platform
/// peak, so there is no fixed threshold: levels are judged against the floor,
/// the lowest sample so far. 15, 8 and 40 dB are starting values to tune.
class LevelDetector {
  LevelDetector({Duration pause = const Duration(milliseconds: 1500)})
    : _pauseSamples = pause.inMilliseconds ~/ kLevelInterval.inMilliseconds;

  final int _pauseSamples;
  double _floor = double.infinity;
  double _previous = double.negativeInfinity;
  double _loudest = double.negativeInfinity; // reached twice in a row
  int _quiet = 0;
  double fill = 0; // the bar, 0..1

  /// Takes a sample; true when speech was heard and the pause has passed.
  bool add(double db) {
    final silent = db <= -100; // digital silence says nothing about the floor
    if (!silent) _floor = math.min(_floor, db);
    _loudest = math.max(_loudest, math.min(_previous, db));
    _previous = db;
    fill = silent ? 0 : ((db - _floor) / 40).clamp(0.0, 1.0);
    final spoken = _loudest >= _floor + 15; // judged again as the floor drops
    _quiet = spoken && (silent || db < _floor + 8) ? _quiet + 1 : 0;
    return _quiet >= _pauseSamples;
  }
}
