// update ntm1: a real-time drive through the app's own trip screen with a stand-in map that writes down every step it is given.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:zardrive_driver/glide.dart' show Road, metres;
import 'package:zardrive_driver/ntrip.dart';

class FakeMaps with MockPlatformInterfaceMixin implements GoogleMapsFlutterPlatform {
  final cars = <(int, LatLng)>[], cams = <(int, Object)>[], anims = <Object>[]; final lineIds = <String>{}; int objects = 0; LatLng? first;
  final clock = Stopwatch()..start();
  void _marks(Iterable<Marker> l) { for (final m in l) { if (m.markerId.value == 'car') cars.add((clock.elapsedMilliseconds, m.position)); } }
  @override
  Widget buildViewWithConfiguration(int creationId, PlatformViewCreatedCallback cb, {required MapWidgetConfiguration widgetConfiguration, MapConfiguration mapConfiguration = const MapConfiguration(), MapObjects mapObjects = const MapObjects()}) {
    if (first == null) { first = widgetConfiguration.initialCameraPosition.target; scheduleMicrotask(() => cb(creationId)); }
    return const ColoredBox(color: Color(0xFFDCE3EA), child: SizedBox.expand());
  }
  @override Future<void> init(int mapId) async {}
  @override Future<void> updateMarkers(MarkerUpdates u, {required int mapId}) async { objects++; _marks(u.markersToAdd); _marks(u.markersToChange); }
  @override Future<void> updatePolylines(PolylineUpdates u, {required int mapId}) async { for (final p in {...u.polylinesToAdd, ...u.polylinesToChange}) { lineIds.add(p.polylineId.value); } }
  @override Future<void> moveCamera(CameraUpdate u, {required int mapId}) async { cams.add((clock.elapsedMilliseconds, u.toJson())); }
  @override Future<void> animateCamera(CameraUpdate u, {required int mapId}) async { anims.add(u.toJson()); }
  @override Future<void> animateCameraWithConfiguration(CameraUpdate u, CameraUpdateAnimationConfiguration c, {required int mapId}) async { anims.add(u.toJson()); }
  @override void dispose({required int mapId}) {}
  @override
  dynamic noSuchMethod(Invocation i) => i.memberName.toString().contains('"on') ? const Stream<Never>.empty() : Future<void>.value();
}

String enc(List<(double, double)> p) {
  final o = StringBuffer(); var a = 0, b = 0;
  void w(int v) { var x = v < 0 ? ~(v << 1) : v << 1; while (x >= 0x20) { o.writeCharCode((0x20 | (x & 0x1f)) + 63); x >>= 5; } o.writeCharCode(x + 63); }
  for (final q in p) { final y = (q.$1 * 1e5).round(), x = (q.$2 * 1e5).round(); w(y - a); w(x - b); a = y; b = x; }
  return o.toString();
}

void main() {
  LiveTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('a drive: even steps, map on the car, new road after a wrong turn, screen not redrawn', (t) async {
    final maps = FakeMaps(); GoogleMapsFlutterPlatform.instance = maps;
    const k = 111320.0; final cx = k * math.cos(34 * math.pi / 180); final road = [(34.0, 71.5), (34.0 + 180 / k, 71.5), (34.0 + 180 / k, 71.5 + 900 / cx)];
    final asked = <Map>[];
    final trip = {'id': 9, 'status': 'started', 'mode': 'fixed', 'fare': 420, 'km': 1, 'category': 'car', 'vehicle': 'car', 'from_text': 'A', 'to_text': 'B', 'from_lat': 34.0, 'from_lng': 71.5, 'to_lat': road[2].$1, 'to_lng': road[2].$2, 'passenger': {'name': 'Test Customer'}};
    NApi.fake = (m, p, b) async { if (p == '/route') { asked.add(b!); return {'geometry': asked.length == 1 ? enc(road) : enc([(b['from_lat'] as double, b['from_lng'] as double), road[2]])}; } if (p == '/trips/9') return trip; throw NErr('no', 404); };
    final gps = StreamController<Map<Object?, Object?>>.broadcast(); final pos = ValueNotifier<LatLng?>(const LatLng(34.0, 71.5));
    await t.pumpWidget(MaterialApp(home: NTripScreen(start: {'base': 'x', 'tok': 'x', 'trip': trip}, toPage: (a, [d]) async {}, pos: pos, gps: gps.stream)));
    final r = math.Random(5), rd = Road(road); const v = 11.0; final t0 = Stopwatch()..start();
    var builds = 0; debugOnRebuildDirtyWidget = (e, _) { if (e.widget is NTripScreen) builds++; };
    for (var i = 0; i < 26; i++) {
      await Future<void>.delayed(Duration(milliseconds: 950 + r.nextInt(100)));
      final p = rd.at(v * t0.elapsedMilliseconds / 1000);
      gps.add({'lat': p.$1 + (r.nextDouble() - .5) * 10 / k, 'lng': p.$2 + (r.nextDouble() - .5) * 10 / cx, 'acc': 8.0, 'spd': v, 'brg': 0.0, 'age': 150, 'mock': false});
      if (i % 3 == 0) pos.value = LatLng(p.$1, p.$2);
    }
    final a = maps.cars.where((c) => c.$1 > 9000).toList(); var lo = 1e9, hi = 0.0, off = 0.0;
    for (var i = 0, j = 0; j < a.length; j++) { while (a[j].$1 - a[i].$1 > 500) { i++; } final dt = a[j].$1 - a[i].$1; if (dt > 400) { final s = (rd.near(a[j].$2.latitude, a[j].$2.longitude).$1 - rd.near(a[i].$2.latitude, a[i].$2.longitude).$1) / dt * 1000; lo = math.min(lo, s); hi = math.max(hi, s); } off = math.max(off, rd.near(a[j].$2.latitude, a[j].$2.longitude).$2); }
    final cam = maps.cams.last.$2 as List, tgt = (cam[1] as Map)['target'] as List, car = maps.cars.last.$2;
    debugPrint('car steps ${maps.cars.length}, camera steps ${maps.cams.length}, speed shown ${lo.toStringAsFixed(1)} to ${hi.toStringAsFixed(1)} m/s (true 11), off the road ${off.toStringAsFixed(2)} m, camera ${metres(tgt[0] as double, tgt[1] as double, car.latitude, car.longitude).toStringAsFixed(2)} m from the car, view $cam, whole-road views ${maps.anims.length}, screen redraws $builds, lines ${maps.lineIds}');
    expect(maps.cars.length, greaterThan(200)); expect(lo, greaterThan(6)); expect(hi, lessThan(17)); expect(off, lessThan(1.5)); expect(maps.cams.length, greaterThan(200));
    expect(metres(tgt[0] as double, tgt[1] as double, car.latitude, car.longitude), lessThan(1)); expect((cam[1] as Map)['bearing'] as double, closeTo(90, 8)); expect(maps.lineIds.contains('done'), true); expect(asked.length, 1); expect(builds, lessThan(6));
    // the round button: next stop shows for a while and the map does not follow
    await t.tap(find.byIcon(Icons.fullscreen)); await t.pump(); await t.tap(find.byIcon(Icons.fullscreen)); await t.pump();
    final n0 = maps.cams.length; await Future<void>.delayed(const Duration(seconds: 2)); expect(maps.cams.length - n0, lessThan(4));
    // another way: 100 m beside the road
    for (var i = 0; i < 11; i++) { await Future<void>.delayed(const Duration(seconds: 1)); final p = rd.at(330); gps.add({'lat': p.$1 + (80 + i * 8) / k, 'lng': p.$2, 'acc': 8.0, 'spd': 8.0, 'brg': 0.0, 'age': 100, 'mock': false}); }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    debugPrint('roads asked ${asked.length}'); expect(asked.length, 2); expect(t.takeException(), isNull);
    debugOnRebuildDirtyWidget = null; await t.pumpWidget(const SizedBox()); await gps.close();
  }, timeout: const Timeout(Duration(minutes: 3)));
}
