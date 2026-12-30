import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:zardrive_driver/glide.dart';

void main() {
  test('30 km/h with uneven updates: never stops, no jump', () {
    var t = 0; final g = Glide(() => t); final r = math.Random(4); const v = 8.33 / 111320;   // degrees a second
    var next = 0; double? was; var lo = 1e9, hi = 0.0;
    for (t = 0; t < 90000; t += 33) {
      if (t >= next) { g.aim(34 + v * t / 1000, 71.5, bearing: 0, zoom: 17, tilt: 30); next = t + 800 + r.nextInt(500); }
      if (was != null && t > 8000) { final s = (g.lat - was) * 111320 / 0.033; lo = math.min(lo, s); hi = math.max(hi, s); }
      was = g.lat;
    }
    print('speed on screen: $lo to $hi m/s (true 8.33)');
    expect(lo, greaterThan(3)); expect(hi, lessThan(16));
  });
  test('camera stays on the car, also right after a finger', () {
    var t = 0; final g = Glide(() => t)..aim(34, 71.5, bearing: 350, zoom: 16, tilt: 0);
    t = 1000; g.aim(34.0001, 71.5, bearing: 10, zoom: 17, tilt: 30); g.start(const View3(34.01, 71.51, 14, 0, 0));
    expect(g.camera().lat, closeTo(34.01, 1e-6));
    double? b; for (t = 1000; t < 1700; t += 33) { final c = g.camera(); if (b != null) expect(Glide.turn(b, c.bearing).abs(), lessThan(8)); b = c.bearing; }
    t = 1800; expect(g.camera().lat, g.lat); t = 4000; expect(g.done, true); expect(g.camera().bearing, closeTo(10, 1e-6));
  });
  test('big jump goes at once, same place does nothing', () {
    var t = 0; final g = Glide(() => t)..aim(34, 71.5); t = 1000;
    expect(g.aim(34, 71.5), false); g.aim(34.1, 71.5); expect(g.lat, 34.1);
  });
}
