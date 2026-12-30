// update jrk2 / jrk3 (owner, 30 Dec 2026: "trip movement, maps slow, jerks, make it more fast"): the motion of the car and the turn-by-turn
// camera on the trip map. A new place arrives about once a second. The glide always goes on from what is on the screen now and lasts a little
// longer than the usual gap, so the car is still moving when the next place comes: no move-stop-move.
// jrk3: the car runs along the road line (also round corners), small GPS errors to the side are left out, and with the speed from the GPS the
// car is shown where it is now, not where it was a second ago. No Flutter or map code here (tested alone).
import 'dart:math' as math;

class View3 {
  const View3(this.lat, this.lng, this.zoom, this.bearing, this.tilt);
  final double lat, lng, zoom, bearing, tilt;
}

double metres(double la1, double lo1, double la2, double lo2) {
  final dy = (la1 - la2) * 111320.0, dx = (lo1 - lo2) * 111320.0 * math.cos(la1 * math.pi / 180);
  return math.sqrt(dx * dx + dy * dy);
}

/// The red road line of the trip, measured in metres from its start.
class Road {
  Road(this.pts) {
    cum.add(0);
    for (var i = 1; i < pts.length; i++) { cum.add(cum[i - 1] + metres(pts[i - 1].$1, pts[i - 1].$2, pts[i].$1, pts[i].$2)); }
  }
  final List<(double, double)> pts;
  final List<double> cum = [];
  double get len => cum.last;

  int _seg(double s) {   // the piece of road that holds metre s
    var lo = 0, hi = cum.length - 2;
    while (lo < hi) { final m = (lo + hi + 1) >> 1; if (cum[m] <= s) { lo = m; } else { hi = m - 1; } }
    return lo;
  }

  (double, double) at(double s) {
    if (s <= 0) return pts.first;
    if (s >= len) return pts.last;
    final i = _seg(s), d = cum[i + 1] - cum[i], k = d <= 0 ? 0.0 : (s - cum[i]) / d, a = pts[i], b = pts[i + 1];
    return (a.$1 + (b.$1 - a.$1) * k, a.$2 + (b.$2 - a.$2) * k);
  }

  /// Direction of the road around metre s (a little behind to a little ahead, so a corner turns the map gradually).
  double heading(double s) {
    final a = at(math.max(0, s - 6)), b = at(math.min(len, s + 18));
    final dx = (b.$2 - a.$2) * math.cos(a.$1 * math.pi / 180), dy = b.$1 - a.$1;
    return (math.atan2(dx, dy) * 180 / math.pi + 360) % 360;
  }

  /// Nearest place on the road: (metres from the start, metres away). Looks near [from] first, so a road that passes twice does not mix up.
  (double, double) near(double la, double lo, {double? from}) {
    if (from != null) { final r = _near(la, lo, _seg((from - 60).clamp(0, len).toDouble()), _seg((from + 400).clamp(0, len).toDouble()) + 1); if (r.$2 < 25) return r; }
    return _near(la, lo, 0, pts.length - 1);
  }

  (double, double) _near(double la, double lo, int i0, int i1) {
    final c = math.cos(la * math.pi / 180) * 111320.0;
    var bs = 0.0, bd = double.infinity;
    for (var i = i0; i < i1 && i + 1 < pts.length; i++) {
      final ax = (pts[i].$2 - lo) * c, ay = (pts[i].$1 - la) * 111320.0, bx = (pts[i + 1].$2 - lo) * c, by = (pts[i + 1].$1 - la) * 111320.0;
      final dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy, k = l2 <= 0 ? 0.0 : (-(ax * dx + ay * dy) / l2).clamp(0.0, 1.0);
      final x = ax + dx * k, y = ay + dy * k, d = math.sqrt(x * x + y * y);
      if (d < bd) { bd = d; bs = cum[i] + (cum[i + 1] - cum[i]) * k; }
    }
    return (bs, bd);
  }
}

class Glide {
  Glide(this.now);
  final int Function() now;
  static const double jump = 250;   // metres: farther than this the car is put there at once
  static const double side = 25;    // metres: a GPS place this close to the road line is shown on the line
  static const int flight = 700;    // ms: from another view to the car

  bool has = false, follow = false;
  double _la0 = 0, _lo0 = 0, _la1 = 0, _lo1 = 0;
  double _z0 = 16, _z1 = 16, _i0 = 0, _i1 = 0;
  double _b = 0, _b1 = 0;           // bearing shown now, bearing wanted by the page
  bool _headUp = false;
  int _t0 = 0, _dur = 1, _at = 0, _ft = 0, _ct = 0;
  double _every = 1000;
  View3? _fly;
  Road? _road;
  bool _path = false;               // moving along the road line (from _s0 to _s1), not straight
  double _s0 = 0, _s1 = 0;
  double _e = -1, _v = 0;           // steadied place on the road (metres) and the last GPS speed
  int _et = 0;

  static double turn(double a, double b) => ((b - a + 540) % 360) - 180;   // the short way round

  double get _f => ((now() - _t0) / _dur).clamp(0.0, 1.0);
  double get _s => _s0 + (_s1 - _s0) * _f;
  (double, double) get place {
    if (_path && _road != null) return _road!.at(_s);
    final f = _f; return (_la0 + (_la1 - _la0) * f, _lo0 + (_lo1 - _lo0) * f);
  }
  double get lat => place.$1;
  double get lng => place.$2;
  double get _want => _path && _headUp && _road != null ? _road!.heading(_s) : _b1;
  bool get done => _f >= 1.0 && (!follow || ((_fly == null || now() - _ft >= flight) && turn(_b, _want).abs() < 0.4));

  /// Metres already driven on the road line, or null when the car is not on it.
  double? get driven => _path && _road != null ? _s : null;
  Road? get road => _road;

  /// No car on the map any more.
  void clear() { has = false; follow = false; _fly = null; _at = 0; _path = false; }
  void unfollow() { follow = false; _fly = null; }

  /// Another road line on the map (new road, other stop) or none.
  void setRoad(Road? r) {
    if (identical(r, _road)) return;
    final p = place, left = math.max(200, _dur - (now() - _t0));
    _road = r; _e = -1;
    if (_path) { _path = false; _la0 = p.$1; _lo0 = p.$2; _t0 = now(); _dur = left; }   // straight on for this moment; the next place finds the new road
  }

  void _view(double? bearing, double? zoom, double? tilt) {
    final f = _f;
    _z0 += (_z1 - _z0) * f; _i0 += (_i1 - _i0) * f;
    if (bearing != null) { _b1 = bearing % 360; _headUp = bearing != 0; }
    _z1 = zoom ?? _z1; _i1 = tilt ?? _i1;
  }

  /// Only the camera view changes (the place comes from the phone's GPS).
  void view({required double bearing, required double zoom, required double tilt}) {
    final p = place, s = _s, f = _f, left = f >= 1.0 ? flight : math.max(300, _dur - (now() - _t0));
    _view(bearing, zoom, tilt);
    if (_path) { _s0 = s; } else { _la0 = p.$1; _lo0 = p.$2; }
    _t0 = now(); _dur = left;
  }

  /// A new place for the car and, in turn-by-turn, the camera view that goes with it. [speed] (m/s), [course] (degrees) and [age] (ms) come
  /// from the phone's GPS when it gives them. Returns false when nothing changed.
  bool aim(double la, double lo, {double? bearing, double? zoom, double? tilt, double? speed, double? course, int age = 0}) {
    final t = now();
    final first = !has;
    final shown = first ? (la, lo) : place, sNow = _s, onNow = !first && _path;
    if (!first && speed != null && speed < 0.8 && metres(_la1, _lo1, la, lo) < 5) {   // standing still: GPS wobble does not move the car
      _v = 0; _e = -1;
      if (bearing == null) return false;
      la = _la1; lo = _lo1;
    }
    final gap = t - _at;
    if (!first && gap < 4000 && gap > 200) _every += (gap.clamp(500, 3000) - _every) * 0.3;
    final span = (_every * (speed != null ? 1.4 : 1.5)).round();
    // the speed for the next second: braking counts at once, so the car does not run ahead at a stop
    final slowing = speed != null && _v > speed && gap < 3000 ? (_v - speed) : 0.0;
    final ahead = speed == null ? 0.0 : math.max(0.0, speed - slowing);
    final lead = ahead > 0.8 ? math.min(ahead * (span + math.min(age, 1500)) / 1000, 45.0) : 0.0;

    // where to: on the road line when the place is close to it
    var path = false, back = false; var s = 0.0;
    final r = _road;
    if (r != null && r.len > 1) {
      final n = r.near(la, lo, from: onNow ? sNow : null);
      if (n.$2 <= side) {
        path = true;
        // the GPS place jumps a few metres to and fro; the speed is steady: most of the step comes from the speed
        var m = n.$1;
        if (speed != null && onNow && _e >= 0 && t - _et < 4000) { final guess = _e + (speed + _v) / 2 * (t - _et) / 1000; if ((m - guess).abs() < 25) m = guess + (m - guess) * 0.3; }
        _e = speed == null ? -1 : m; _et = t;
        s = math.min(r.len, m + lead);
        if (onNow && s < sNow && sNow - s < 20) {   // a small GPS error or braking: never backwards; standing still a little ahead: eased back
          if (speed != null && speed < 0.8 && sNow - s > 3) { back = true; } else { s = sNow; }
        }
        final p = r.at(s); la = p.$1; lo = p.$2;
      }
    }
    if (!path && lead > 0 && course != null) {
      final a = course * math.pi / 180; la += lead * math.cos(a) / 111320.0; lo += lead * math.sin(a) / (111320.0 * math.cos(la * math.pi / 180));
    }
    if (speed != null) _v = speed;
    if (first) {
      has = true; _path = path; _s0 = _s1 = s; _la0 = _la1 = la; _lo0 = _lo1 = lo; _t0 = t; _dur = 1; _at = t;
      if (bearing != null) { _b = _b1 = bearing % 360; _headUp = bearing != 0; } _z0 = _z1 = zoom ?? _z1; _i0 = _i1 = tilt ?? _i1; return true;
    }
    final moved = metres(_la1, _lo1, la, lo) > 0.3;
    if (!moved && bearing == null) { if (speed != null) _at = t; return false; }
    final left = _f >= 1.0 ? flight : math.max(300, _dur - (t - _t0));
    _view(bearing, zoom, tilt);
    if (moved) { _at = t; _dur = back ? 3000 : span; } else { _dur = left; }
    // from where: what is on the screen now
    final far = metres(shown.$1, shown.$2, la, lo) > jump;
    if (path && !far) {
      if (onNow) { _s0 = sNow; }
      else { final q = r!.near(shown.$1, shown.$2, from: s); if (q.$2 < 3) { _s0 = q.$1; } else { path = false; } }   // not on the line yet: straight to it first
    } else if (path) { _s0 = s; }
    _path = path; _s1 = s;
    _la0 = far ? la : shown.$1; _lo0 = far ? lo : shown.$2; _la1 = la; _lo1 = lo; _t0 = t;
    return true;
  }

  /// Turn-by-turn starts (or goes on after a finger moved the map): the camera flies from where it is to the car, then stays on it.
  void start(View3 from) { follow = true; _fly = from; _ft = now(); _ct = 0; _b = _want; }

  /// The camera view for this moment. The map turns evenly towards the road direction.
  View3 camera() {
    final t = now(), f = _f, p = place, dt = _ct == 0 ? 0 : math.min(t - _ct, 120); _ct = t;
    _b = (_b + turn(_b, _want) * (1 - math.exp(-dt / 420)) + 360) % 360;
    final v = View3(p.$1, p.$2, _z0 + (_z1 - _z0) * f, _b, _i0 + (_i1 - _i0) * f), a = _fly;
    if (a == null) return v;
    final k = ((t - _ft) / flight).clamp(0.0, 1.0);
    if (k >= 1.0) { _fly = null; return v; }
    final w = k * k * (3 - 2 * k);
    return View3(a.lat + (v.lat - a.lat) * w, a.lng + (v.lng - a.lng) * w, a.zoom + (v.zoom - a.zoom) * w, (a.bearing + turn(a.bearing, v.bearing) * w + 360) % 360, a.tilt + (v.tilt - a.tilt) * w);
  }
}

/// How often the map takes a step: up to 60 a second on phones that draw fast, 30 normally, fewer when the phone is busy, weak or hot.
/// The phone always comes first: after each step it rests at least twice as long as the step took, so taps, the page and the ring are never held up.
class Pace {
  int ms = 33;
  double _avg = 12, _took = 4;
  int _n = 0;
  int get rest => math.max(ms, math.min((_took * 3).round(), 250));

  /// [t] = milliseconds until the phone had carried out the last step.
  void took(int t) { _took += (t.clamp(0, 400) - _took) * (t > _took ? 0.5 : 0.1); }   // slows down at once, speeds up slowly

  /// [frame] = milliseconds the phone needed for one picture.
  void frame(double frame) {
    _avg += (frame.clamp(0, 200) - _avg) * 0.05;
    if (++_n < 60) return;
    final want = ms == 16 ? (_avg > 13 ? 33 : 16) : ms == 33 ? (_avg < 7 && _took < 5 ? 16 : _avg > 30 ? 66 : 33) : (_avg < 20 ? 33 : _avg > 60 ? 120 : 66);
    if (want != ms) { ms = want; _n = 0; }
  }
}
