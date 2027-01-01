// Automatic check only (never in a rider build): the app's own trip screen with the real map and real phone GPS, and a stand-in server.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'gmap.dart';
import 'ntrip.dart';
const food = MethodChannel('zr/food');
final gps = StreamController<Map<Object?, Object?>>.broadcast(); final pos = ValueNotifier<LatLng?>(const LatLng(34.0, 71.5));
String enc(List<List<double>> p) { final o = StringBuffer(); var a = 0, b = 0;
  void w(int v) { var x = v < 0 ? ~(v << 1) : v << 1; while (x >= 0x20) { o.writeCharCode((0x20 | (x & 0x1f)) + 63); x >>= 5; } o.writeCharCode(x + 63); }
  for (final q in p) { final y = (q[0] * 1e5).round(), x = (q[1] * 1e5).round(); w(y - a); w(x - b); a = y; b = x; } return o.toString(); }
void main() { WidgetsFlutterBinding.ensureInitialized();
  final trip = {'id': 9, 'status': 'started', 'mode': 'fixed', 'fare': 420, 'km': 1, 'category': 'car', 'vehicle': 'car', 'from_text': 'University Town', 'to_text': 'Hayatabad', 'from_lat': 34.0, 'from_lng': 71.5, 'to_lat': 34.0027, 'to_lng': 71.5092, 'passenger': {'name': 'Test Customer', 'rating': 4.8}};
  NApi.fake = (m, p, b) async { if (p == '/route') { print('ZRROUTE'); return {'geometry': enc([[34.0, 71.5], [34.0027, 71.5], [34.0027, 71.5092]])}; } if (p == '/trips/9') return trip; throw NErr('no', 404); };
  BaseMapState.stepSeen = (p, ms) => print('ZRSTEP ${DateTime.now().millisecondsSinceEpoch} ${p.latitude} ${p.longitude} $ms');
  food.setMethodCallHandler((c) async { if (c.method == 'pos') { final m = c.arguments as Map; print('ZRPOS ${DateTime.now().millisecondsSinceEpoch} ${m['lat']} ${m['lng']} ${m['spd']} ${m['age']} ${m['acc']}'); gps.add(m); } return null; });
  runApp(MaterialApp(debugShowCheckedModeBanner: false, home: NTripScreen(start: {'base': 'x', 'tok': 'x', 'trip': trip, 'nav': {'to': 'https://maps.google.com'}}, toPage: (a, [d]) async {}, pos: pos, gps: gps.stream)));
  Future.delayed(const Duration(seconds: 4), () async { await food.invokeMethod('follow', {'on': 1}); print('ZRON');
    for (var i = 0; i < 125; i++) { await Future.delayed(const Duration(seconds: 1)); final sw = Stopwatch()..start(); await food.invokeMethod<String>('fix'); print('ZRFIX ${sw.elapsedMilliseconds}'); } print('ZROFF'); });
}
