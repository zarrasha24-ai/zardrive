// update jrk2 (owner, 30 Dec 2026: "screens movement with jerks"): the motion of the car and the turn-by-turn camera on the trip map.
// A new place arrives about once a second, not evenly. The glide always goes on from what is on the screen now and lasts a little longer
// than the usual gap, so the car is still moving when the next place comes: no move-stop-move. No Flutter or map code here (tested alone).
import 'dart:math' as math;

class View3 {
  const View3(this.lat, this.lng, this.zoom, this.bearing, this.tilt);
  final double lat, lng, zoom, bearing, tilt;
}

class Glide {
  Glide(this.now);
  final int Function() now;
  static const double jump = 250;   // metres: farther than this the car is put there at once
  static const int flight = 700;    // ms: from another view to the car

  bool has = false, follow = false;
  double _la0 = 0, _lo0 = 0, _la1 = 0, _lo1 = 0;
  double _b0 = 0, _b1 = 0, _z0 = 16, _z1 = 16, _i0 = 0, _i1 = 0;
  int _t0 = 0, _dur = 1, _at = 0, _ft = 0;
  double _every = 1000;
  View3? _fly;

  static double metres(double la1, double lo1, double la2, double lo2) {
    final dy = (la1 - la2) * 111320.0, dx = (lo1 - lo2) * 111320.0 * math.cos(la1 * math.pi / 180);
    return math.sqrt(dx * dx + dy * dy);
  }
  static double turn(double a, double b) => ((b - a + 540) % 360) - 180;   // the short way round

  double get _f => ((now() - _t0) / _dur).clamp(0.0, 1.0);
  double get lat { final f = _f; return _la0 + (_la1 - _la0) * f; }
  double get lng { final f = _f; return _lo0 + (_lo1 - _lo0) * f; }
  bool get done => _f >= 1.0 && (_fly == null || now() - _ft >= flight);

  /// No car on the map any more.
  void clear() { has = false; follow = false; _fly = null; _at = 0; }
  void unfollow() { follow = false; _fly = null; }

  /// A new place for the car and, in turn-by-turn, the camera view that goes with it. Returns false when nothing changed.
  bool aim(double la, double lo, {double? bearing, double? zoom, double? tilt}) {
    final t = now();
    if (!has) { has = true; _la0 = _la1 = la; _lo0 = _lo1 = lo; _t0 = t; _dur = 1; _at = t; _b0 = _b1 = bearing ?? _b1; _z0 = _z1 = zoom ?? _z1; _i0 = _i1 = tilt ?? _i1; return true; }
    final moved = metres(_la1, _lo1, la, lo) > 0.3;
    if (!moved && bearing == null) return false;
    final f = _f, hla = lat, hlo = lng;
    _b0 = (_b0 + turn(_b0, _b1) * f) % 360; _z0 += (_z1 - _z0) * f; _i0 += (_i1 - _i0) * f;
    _b1 = bearing ?? _b1; _z1 = zoom ?? _z1; _i1 = tilt ?? _i1;
    if (moved) {
      if (t - _at < 4000) _every += ((t - _at).clamp(500, 3000) - _every) * 0.3;
      _at = t; _dur = (_every * 1.5).round();   // covers a late update too
    } else {
      _dur = f >= 1.0 ? flight : math.max(300, _dur - (t - _t0));
    }
    final far = metres(hla, hlo, la, lo) > jump;
    _la0 = far ? la : hla; _lo0 = far ? lo : hlo; _la1 = la; _lo1 = lo; _t0 = t;
    return true;
  }

  /// Turn-by-turn starts (or goes on after a finger moved the map): the camera flies from where it is to the car, then stays on it.
  void start(View3 from) { follow = true; _fly = from; _ft = now(); }

  /// The camera view for this moment.
  View3 camera() {
    final f = _f, v = View3(lat, lng, _z0 + (_z1 - _z0) * f, (_b0 + turn(_b0, _b1) * f + 360) % 360, _i0 + (_i1 - _i0) * f), a = _fly;
    if (a == null) return v;
    final k = ((now() - _ft) / flight).clamp(0.0, 1.0);
    if (k >= 1.0) { _fly = null; return v; }
    final w = k * k * (3 - 2 * k);
    return View3(a.lat + (v.lat - a.lat) * w, a.lng + (v.lng - a.lng) * w, a.zoom + (v.zoom - a.zoom) * w, (a.bearing + turn(a.bearing, v.bearing) * w + 360) % 360, a.tilt + (v.tilt - a.tilt) * w);
  }
}
