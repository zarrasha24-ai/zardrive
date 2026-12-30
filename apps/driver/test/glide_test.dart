import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:zardrive_driver/glide.dart';

const k = 111320.0;
void main() {
  test('page places only, uneven: never stops, no jump', () {
    var t = 0; final g = Glide(() => t); final r = math.Random(4); const v = 8.33 / k;
    var next = 0; double? was; var lo = 1e9, hi = 0.0;
    for (t = 0; t < 90000; t += 33) {
      if (t >= next) { g.aim(34 + v * t / 1000, 71.5, bearing: 1, zoom: 17, tilt: 30); next = t + 800 + r.nextInt(500); }
      if (was != null && t > 8000) { final s = (g.lat - was) * k / 0.033; lo = math.min(lo, s); hi = math.max(hi, s); }
      was = g.lat;
    }
    print('page only: $lo to $hi m/s (true 8.33)');
    expect(lo, greaterThan(3)); expect(hi, lessThan(16));
  });

  test('phone GPS on a road with a corner and wobble: on the line, even speed, shown where the car is now', () {
    final cx = math.cos(34 * math.pi / 180) * k;
    final road = Road([(34.0, 71.5), (34.0 + 300 / k, 71.5), (34.0 + 300 / k, 71.5 + 600 / cx)]);
    expect(road.len, closeTo(900, 2));
    var t = 0; final g = Glide(() => t)..setRoad(road); final r = math.Random(7); const v = 11.0;
    var next = 0; double? was, wb; var lo = 1e9, hi = 0.0, lag = 0.0, off = 0.0, spin = 0.0; var follow = false;
    for (t = 0; t < 75000; t += 33) {
      final real = v * t / 1000;
      if (t >= next) {
        const age = 200; final p = road.at(v * math.max(0, t - age) / 1000);
        g.aim(p.$1 + (r.nextDouble() - .5) * 12 / k, p.$2 + (r.nextDouble() - .5) * 12 / cx, speed: v + r.nextDouble() - .5, course: 0, age: age);
        g.view(bearing: 5, zoom: 17, tilt: 30); if (!follow) { follow = true; g.start(const View3(34, 71.5, 16, 0, 0)); }
        next = t + 950 + r.nextInt(150);
      }
      final c = g.camera(); final n = road.near(c.lat, c.lng);
      if (t > 5000) {
        off = math.max(off, n.$2); lag = math.max(lag, (n.$1 - real).abs());
        if (was != null) { final s = (n.$1 - was) / 0.033; lo = math.min(lo, s); hi = math.max(hi, s); }
        if (wb != null) spin = math.max(spin, Glide.turn(wb, c.bearing).abs() / 0.033);
      }
      was = n.$1; wb = c.bearing;
    }
    print('GPS on road: $lo to $hi m/s (true 11), most ${lag.toStringAsFixed(1)} m from the real place, ${off.toStringAsFixed(2)} m off the line, map turns at most ${spin.toStringAsFixed(0)} degrees a second');
    expect(lo, greaterThan(6)); expect(hi, lessThan(16)); expect(lag, lessThan(12)); expect(off, lessThan(1)); expect(spin, lessThan(150));
    expect(Glide.turn(g.camera().bearing, 90).abs(), lessThan(3));
  });

  test('braking and stopping: right place, no wobble', () {
    final road = Road([(34.0, 71.5), (34.0 + 500 / k, 71.5)]);
    var t = 0; final g = Glide(() => t)..setRoad(road); final r = math.Random(3); var was = 0.0, back = 0.0;
    double v(double s) => s < 15 ? 10 : math.max(0, 10 - 2.5 * (s - 15)); double d(double s) => s < 15 ? 10 * s : s < 19 ? 150 + 10 * (s - 15) - 1.25 * (s - 15) * (s - 15) : 170;
    for (t = 0; t < 40000; t += 33) {
      if (t % 990 == 0) { final s = t / 1000; g.aim(34.0 + (d(s) + (r.nextDouble() - .5) * 6) / k, 71.5, speed: v(s), course: 0); }
      final x = road.near(g.lat, g.lng).$1; if (t > 2000) back = math.max(back, was - x); was = x;
    }
    print('stop: ${was.toStringAsFixed(1)} m (real 170), fastest backwards ${(back / .033).toStringAsFixed(2)} m/s');
    expect(back / .033, lessThan(3)); expect(was, closeTo(170, 5));
  });

  test('off the road: goes to the real place; a new road line makes no jump', () {
    final a = Road([(34.0, 71.5), (34.0 + 500 / k, 71.5)]), b = Road([(34.0 + 40 / k, 71.5), (34.0 + 500 / k, 71.5)]);
    var t = 0; final g = Glide(() => t)..setRoad(a); (double, double)? was; var jump = 0.0;
    for (t = 0; t < 30000; t += 33) {
      if (t % 990 == 0) { final s = t / 1000; g.aim(34.0 + 6 * s / k, 71.5 + (s > 15 ? (s - 15) * 6 : 0) / (k * .829), speed: 6, course: s > 15 ? 45 : 0); }
      if (t == 9900) g.setRoad(b);
      if (was != null) jump = math.max(jump, metres(was.$1, was.$2, g.lat, g.lng)); was = g.place;
    }
    print('largest single step ${jump.toStringAsFixed(2)} m');
    expect(jump, lessThan(1.6)); expect(g.driven, isNull); expect(metres(g.lat, g.lng, 34.0 + 6 * 30 / k, 71.5 + 90 / (k * .829)), lessThan(12));
  });

  test('camera flies to the car after a finger, then stays on it', () {
    var t = 0; final g = Glide(() => t)..aim(34, 71.5, bearing: 350, zoom: 16, tilt: 0);
    t = 1000; g.aim(34.0001, 71.5, bearing: 10, zoom: 17, tilt: 30); g.start(const View3(34.01, 71.51, 14, 0, 0));
    expect(g.camera().lat, closeTo(34.01, 1e-6));
    double? b; for (t = 1000; t < 1700; t += 33) { final c = g.camera(); if (b != null) expect(Glide.turn(b, c.bearing).abs(), lessThan(8)); b = c.bearing; }
    t = 1800; expect(g.camera().lat, g.lat); for (; t < 6000; t += 33) { g.camera(); } expect(g.done, true); expect(g.camera().bearing, closeTo(10, 0.5));
  });

  test('big jump goes at once, same place does nothing', () {
    var t = 0; final g = Glide(() => t)..aim(34, 71.5); t = 1000;
    expect(g.aim(34, 71.5), false); g.aim(34.1, 71.5); expect(g.lat, 34.1);
  });

  test('pace: fast phone 60 steps, weak phone few, and it always rests', () {
    final p = Pace(); for (var i = 0; i < 300; i++) { p.frame(4); p.took(2); } expect(p.rest, 16);
    for (var i = 0; i < 600; i++) { p.frame(45); } expect(p.ms, 66); for (var i = 0; i < 600; i++) { p.frame(12); } expect(p.ms, 33);
    p.took(80); p.took(80); p.took(80); expect(p.rest, greaterThan(150)); for (var i = 0; i < 80; i++) { p.took(3); } expect(p.rest, 33);
  });
}
