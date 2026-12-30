// Automatic check only (never in a rider build): the real map + the real phone GPS part, driven by a made-up GPS drive.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/scheduler.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'gmap.dart';
const food = MethodChannel('zr/food');
void main() { WidgetsFlutterBinding.ensureInitialized(); runApp(const MaterialApp(home: App())); }
class App extends StatefulWidget { const App({super.key}); @override State<App> createState() => _A(); }
class _A extends State<App> {
  late final WebViewController web; late final GBridge b; var pages = 0; final slow = <int>[]; var frames = 0;
  static const road = [[34.0, 71.5], [34.0027, 71.5], [34.0027, 71.5065]];
  void send(Map m) => b.onMessage(jsonEncode(m));
  @override void initState() { super.initState();
    web = WebViewController()..setJavaScriptMode(JavaScriptMode.unrestricted)..setBackgroundColor(Colors.transparent)
      ..loadHtmlString('<body style="margin:0;background:transparent"><div style="position:fixed;bottom:0;left:0;right:0;height:40%;background:#fff;border-radius:20px 20px 0 0;padding:20px;font:20px sans-serif">Trip Card</div></body>');
    b = GBridge(web, () => context); b.layoutSeen.value = true;
    BaseMapState.stepSeen = (p, ms) => print('ZRSTEP ${DateTime.now().millisecondsSinceEpoch} ${p.latitude} ${p.longitude} $ms');
    SchedulerBinding.instance.addTimingsCallback((l) { for (final x in l) { frames++; if (x.totalSpan.inMilliseconds > 50) slow.add(x.totalSpan.inMilliseconds); } });
    food.setMethodCallHandler((c) async { if (c.method == 'pos') { final m = c.arguments as Map; print('ZRPOS ${DateTime.now().millisecondsSinceEpoch} ${m['lat']} ${m['lng']} ${m['spd']} ${m['age']} ${m['acc']}'); b.gps.add(m); } return null; });
    WidgetsBinding.instance.addPostFrameCallback((_) => go());
  }
  Future<void> go() async {
    await Future.delayed(const Duration(seconds: 6));
    await food.invokeMethod('follow', {'on': 1}); print('ZRON');
    b.onMessage(jsonEncode({'cmd': 'layout', 'rects': [], 'top': 0, 'bottom': 340}));
    scene(34.0, 71.5, true); var la = 34.0, lo = 71.5;
    // the page: asks for the GPS every second, camera every second, the whole drawing again every 3 seconds (as the live page does)
    for (var i = 0; i < 110; i++) {
      await Future.delayed(const Duration(seconds: 1));
      final sw = Stopwatch()..start(); final r = await food.invokeMethod<String>('fix'); final us = sw.elapsedMilliseconds;
      print('ZRFIX $us $r'); final j = jsonDecode(r ?? '{}'); if (j['lat'] != null) { la = (j['lat'] as num).toDouble(); lo = (j['lng'] as num).toDouble(); }
      send({'cmd': 'camera', 'lat': la, 'lng': lo, 'zoom': 17, 'bearing': lo > 71.5002 ? 90 : 0.5, 'tilt': 30});
      if (i % 3 == 0) scene(la, lo, i % 6 == 0);
    }
    print('ZRFRAMES $frames slow ${slow.length} worst ${slow.isEmpty ? 0 : (slow..sort()).last}');
    await food.invokeMethod('follow', {'on': 0}); print('ZROFF');
  }
  void scene(double la, double lo, bool arrow) => send({'cmd': 'scene', 'pins': [{'lat': 34.0, 'lng': 71.5, 'kind': 'from'}, {'lat': 34.0027, 'lng': 71.5065, 'kind': 'to'}, {'lat': la, 'lng': lo, 'kind': 'car'}, if (arrow) {'lat': 34.0027, 'lng': 71.5, 'kind': 'label', 'text': '↱', 'dark': true}],
    'lines': [road], 'grey': [[[34.0, 71.5], [la, lo]]], 'dots': []});
  @override Widget build(BuildContext c) => Stack(children: [BaseMap(bridge: b), HitFilter(on: true, rects: const [], child: WebViewWidget(controller: web))]);
}
