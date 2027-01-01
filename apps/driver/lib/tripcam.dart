// update ntm1 (owner, 1 Jan 2027: "go smooth trip"): what the map on the app's own trip screen looks at, moment by moment.
// A new road is shown whole for a few seconds, then the map follows the car; while waiting for the customer the road to the drop-off stays.
// The same rules as the turn-by-turn map: nearer when slow or close to the stop, tilted only while really driving. No Flutter here (tested alone).
import 'dart:math' as math;

class TripCam {
  TripCam(this.now);
  final int Function() now;
  static const int whole = 5000, button = 10000, offFor = 8000, again = 25000;
  int _hold = 0, _outAt = 0, _offAt = 0, _routeAt = -again, _step = 0;
  double zoom = 17, _v = 0;
  bool _tilt = false;

  /// A new road to the next stop was drawn: it is shown whole for a few seconds.
  void newRoad() { _hold = now() + whole; _step = 0; }

  /// The round button: 1 = follow me, 2 = next stop, 0 = whole road. The last two stay 10 seconds.
  int press(bool waiting) {
    _step = (_step + 1) % 3;
    _hold = _step == 1 ? 0 : now() + button;
    if (waiting && _step == 1) _hold = now() + button;
    return _step;
  }

  /// Follow the car now? Not while the whole road is shown, and not while waiting for the customer.
  bool follow(String status) => now() >= _hold && (status == 'accepted' || status == 'started');

  void speed(double v) { _v = _v * 0.5 + math.max(0, v) * 0.5; }

  /// Zoom and tilt. Zooms in at once, out only after 10 seconds, so the map does not pump.
  (double, double) look(double toStop, bool pickup) {
    final want = toStop < 250 ? 17.5 : _v < 7 ? 17.0 : _v < 13 ? 16.5 : 16.0;
    if (want > zoom) { zoom = want; _outAt = now(); } else if (want < zoom && now() - _outAt > 10000) { zoom = want; _outAt = now(); }
    _tilt = _v > 3 ? true : _v < 1 ? false : _tilt;
    return (zoom, _tilt && !(pickup && toStop < 200) ? 30.0 : 0.0);
  }

  void routed() { _routeAt = now(); _offAt = 0; }

  /// The car left the road line ([off] metres away) for 8 seconds: a new road is needed, at most every 25 seconds.
  bool lost(double off) {
    if (off < 60) { _offAt = 0; return false; }
    if (_offAt == 0) _offAt = now();
    return now() - _offAt >= offFor && now() - _routeAt >= again;
  }
}
