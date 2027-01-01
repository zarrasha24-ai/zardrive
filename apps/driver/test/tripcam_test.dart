import 'package:flutter_test/flutter_test.dart';
import 'package:zardrive_driver/tripcam.dart';

void main() {
  test('new road whole for 5 seconds, then the map follows; waiting for the customer: no following', () {
    var t = 100000; final c = TripCam(() => t)..newRoad();
    expect(c.follow('accepted'), false); t += 5001; expect(c.follow('accepted'), true); expect(c.follow('started'), true); expect(c.follow('arrived'), false);
  });
  test('round button: me, next stop, whole road; back to following by itself after 10 seconds', () {
    var t = 100000; final c = TripCam(() => t);
    expect(c.press(false), 1); expect(c.follow('started'), true);
    expect(c.press(false), 2); expect(c.follow('started'), false); expect(c.press(false), 0); expect(c.follow('started'), false); t += 10001; expect(c.follow('started'), true);
  });
  test('zoom: in at once near the stop, out only after 10 seconds; tilt only while driving', () {
    var t = 100000; final c = TripCam(() => t);
    for (var i = 0; i < 8; i++) { c.speed(18); } t += 20000;
    expect(c.look(3000, false), (16.0, 30.0)); expect(c.look(200, false), (17.5, 30.0));
    t += 3000; expect(c.look(3000, false).$1, 17.5); t += 8000; expect(c.look(3000, false).$1, 16.0);
    expect(c.look(150, true).$2, 0); for (var i = 0; i < 8; i++) { c.speed(0); } expect(c.look(3000, false).$2, 0);
  });
  test('another way taken: new road after 8 seconds, at most every 25', () {
    var t = 100000; final c = TripCam(() => t)..routed(); t += 30000;
    expect(c.lost(80), false); t += 4000; expect(c.lost(20), false); expect(c.lost(90), false); t += 8000; expect(c.lost(90), true); c.routed();
    expect(c.lost(90), false); t += 9000; expect(c.lost(90), false); t += 17000; expect(c.lost(90), true);
  });
}
