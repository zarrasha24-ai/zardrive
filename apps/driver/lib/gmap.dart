// Google's native map inside the Zarrasha Rides apps (Maps SDK for Android: free, unlimited).
// The web screens ask for it through the JavaScript channel "ZRNative":
//   {cmd:'pick', id, title, lat, lng}  → full-screen map with the red pin; the address comes from our own place list (asked from the page)
//   {cmd:'track', title, chip, pins, lines, buttons} and {cmd:'update', …} → live map of a trip or request
// Only the map is Google's. Search, addresses and routes stay Zarrasha's own (free).
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart' show GoogleMapsFlutterPlatform, MarkerUpdates, PolylineUpdates;
import 'package:webview_flutter/webview_flutter.dart';

import 'glide.dart';

const Color _red = Color(0xFFCC021B);
const Color _ink = Color(0xFF111418);

class GBridge {
  GBridge(this.web, this.context);
  final WebViewController? web;   // update ntm1: null = a map without a page (the app's own trip screen)
  final BuildContext Function() context;
  final _addr = StreamController<Map<String, dynamic>>.broadcast();
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  bool _trackOpen = false;
  // Google's map under the whole app (version 2): where the page takes taps, the map padding, what to draw, camera moves
  final rects = ValueNotifier<List<Rect>>(const []);
  final layoutSeen = ValueNotifier<bool>(false);
  final insets = ValueNotifier<EdgeInsets>(EdgeInsets.zero);
  final scene = ValueNotifier<Map<String, dynamic>>(const {});
  // update 489: night map for turn-by-turn (the page says when)
  final night = ValueNotifier<bool>(false);
  final _cam = StreamController<Map<String, dynamic>>.broadcast();
  // update jrk3: the phone's own GPS, once a second during a trip, straight to the map (not through the page)
  final gps = StreamController<Map<Object?, Object?>>.broadcast();

  /** A new page is loading: until it reports its layout, the page takes every tap. */
  void pageStarted() { layoutSeen.value = false; _lastScene = ''; _lastLayout = ''; }

  // update 580 (owner, 4 Dec 2026: the map moves slowly on a trip): the same drawing or tap areas sent again are skipped, so the
  // map and the page above it are not rebuilt for nothing.
  String _lastScene = '', _lastLayout = '';

  void onMessage(String raw) {
    if (raw.startsWith('{"cmd":"scene"')) { if (raw == _lastScene) return; _lastScene = raw; }
    if (raw.startsWith('{"cmd":"layout"')) { if (raw == _lastLayout) return; _lastLayout = raw; }
    Map<String, dynamic> m;
    try {
      m = Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    switch (m['cmd']) {
      case 'pick':
        _pick(m);
        break;
      case 'addr':
        _addr.add(m);
        break;
      case 'track':
        _track(m);
        break;
      case 'update':
        _updates.add(m);
        break;
      case 'close':
        if (_trackOpen) Navigator.of(context()).maybePop();
        break;
      case 'layout':
        rects.value = (m['rects'] is List ? m['rects'] as List : const []).whereType<List>().where((r) => r.length >= 4)
            .map((r) => Rect.fromLTWH(_num(r[0], 0), _num(r[1], 0), _num(r[2], 0), _num(r[3], 0))).toList();
        insets.value = EdgeInsets.only(top: _num(m['top'], 0), bottom: _num(m['bottom'], 0));
        layoutSeen.value = true;
        break;
      case 'scene':
        scene.value = m;
        break;
      case 'camera':
      case 'fit':
        _cam.add(m);
        break;
      case 'style':
        night.value = m['night'] == 1 || m['night'] == true;
        break;
    }
  }

  Future<void> _js(String code) async {
    try {
      await web?.runJavaScript(code);
    } catch (_) {}
  }

  static double _num(dynamic v, double d) => v is num ? v.toDouble() : (double.tryParse('$v') ?? d);

  Future<void> _pick(Map<String, dynamic> m) async {
    final id = (m['id'] as num?)?.toInt() ?? 0;
    final start = LatLng(_num(m['lat'], 34.0086), _num(m['lng'], 71.5249));
    final r = await Navigator.of(context()).push<Map<String, dynamic>>(MaterialPageRoute(
        builder: (_) => PickScreen(bridge: this, id: id, title: '${m['title'] ?? 'Choose the place'}', start: start)));
    await _js('window.ZD && ZD.gm && ZD.gm._done($id, ${jsonEncode(r)})');
  }

  void askAddress(int id, LatLng p) => _js('window.ZD && ZD.gm && ZD.gm._addr($id, ${p.latitude}, ${p.longitude})');

  Future<void> _track(Map<String, dynamic> m) async {
    if (_trackOpen) {
      _updates.add(m);
      return;
    }
    _trackOpen = true;
    final r = await Navigator.of(context()).push<int>(MaterialPageRoute(builder: (_) => TrackScreen(bridge: this, first: m)));
    _trackOpen = false;
    await _js(r != null ? 'window.ZD && ZD.gm && ZD.gm._button($r)' : 'window.ZD && ZD.gm && ZD.gm._closed()');
  }
}

/// Round marker with a letter or an icon (drawn once, cached).
final Map<String, BitmapDescriptor> _icons = {};
Future<BitmapDescriptor> _dot(String key, Color bg, {String text = '', IconData? icon, double size = 34}) async {
  final hit = _icons[key];
  if (hit != null) return hit;
  const scale = 3.0;
  final s = size * scale;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawCircle(Offset(s / 2, s / 2), s / 2, Paint()..color = Colors.white);
  c.drawCircle(Offset(s / 2, s / 2), s / 2 - 3 * scale, Paint()..color = bg);
  final tp = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: icon != null ? String.fromCharCode(icon.codePoint) : text,
      style: TextStyle(color: Colors.white, fontSize: s * (icon != null ? 0.56 : 0.46), fontWeight: FontWeight.w700, fontFamily: icon?.fontFamily, package: icon?.fontPackage),
    ),
  )..layout();
  tp.paint(c, Offset((s - tp.width) / 2, (s - tp.height) / 2));
  final img = await rec.endRecording().toImage(s.toInt(), s.toInt());
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  final d = BitmapDescriptor.bytes(bytes!.buffer.asUint8List(), width: size, height: size);
  _icons[key] = d;
  return d;
}

/// Update 470: a small text label on the map ("4 min" at the pick-up, "Arrive by 11:43" at the drop). Our own design.
Future<BitmapDescriptor> _label(String text, bool dark) async {
  final key = 'lbl_${dark ? 1 : 0}_$text';
  final hit = _icons[key];
  if (hit != null) return hit;
  const scale = 3.0;
  final tp = TextPainter(text: TextSpan(text: text, style: TextStyle(fontSize: 13 * scale, fontWeight: FontWeight.w700, color: dark ? Colors.white : _ink)), textDirection: TextDirection.ltr)..layout();
  final w = tp.width + 20 * scale, h = tp.height + 14 * scale, tip = 7 * scale;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final body = RRect.fromRectAndRadius(Rect.fromLTWH(2 * scale, 2 * scale, w, h), const Radius.circular(12 * scale));
  final shadow = Paint()..color = const Color(0x33000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2 * scale);
  c.drawRRect(body.shift(const Offset(0, 1.5 * scale)), shadow);
  final fill = Paint()..color = dark ? _ink : Colors.white;
  c.drawRRect(body, fill);
  final path = Path()..moveTo(2 * scale + w / 2 - tip, 2 * scale + h - 1)..lineTo(2 * scale + w / 2, 2 * scale + h + tip)..lineTo(2 * scale + w / 2 + tip, 2 * scale + h - 1)..close();
  c.drawPath(path, fill);
  tp.paint(c, Offset(2 * scale + 10 * scale, 2 * scale + 7 * scale));
  final iw = (w + 4 * scale).ceil(), ih = (h + tip + 4 * scale).ceil();
  final img = await rec.endRecording().toImage(iw, ih);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  final d = BitmapDescriptor.bytes(bytes!.buffer.asUint8List(), width: iw / scale, height: ih / scale);
  _icons[key] = d;
  return d;
}

/// Update 466: top-view car or motorbike (turns with the rider's direction).
Future<BitmapDescriptor> _veh(String kind) async {
  final key = 'veh_$kind';
  final hit = _icons[key];
  if (hit != null) return hit;
  const size = 40.0, scale = 3.0;
  const s = size * scale;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  RRect rr(double x, double y, double w, double h, double r) => RRect.fromRectAndRadius(Rect.fromLTWH(x * scale, y * scale, w * scale, h * scale), Radius.circular(r * scale));
  c.drawCircle(const Offset(s / 2, s / 2), s / 2, Paint()..color = Colors.white);
  c.drawCircle(const Offset(s / 2, s / 2), s / 2 - 1.5 * scale, Paint()..color = _ink..style = PaintingStyle.stroke..strokeWidth = 2 * scale);
  final ink = Paint()..color = _ink;
  if (kind == 'bike') {
    c.drawRRect(rr(18, 5.5, 4, 8, 2), ink);
    c.drawRRect(rr(18, 26.5, 4, 8, 2), ink);
    c.drawRRect(rr(16.2, 11.5, 7.6, 17, 3.8), Paint()..color = _red);
    c.drawRRect(rr(11, 13, 18, 2.6, 1.3), ink);
    c.drawCircle(const Offset(20 * scale, 22 * scale), 2.4 * scale, ink);
  } else {
    final glass = Paint()..color = const Color(0xFFA9BCCF);
    c.drawRRect(rr(13, 6.5, 14, 27, 5.5), ink);
    c.drawRRect(rr(15, 11, 10, 6.5, 2), glass);
    c.drawRRect(rr(15, 25, 10, 4.5, 1.6), glass);
  }
  final img = await rec.endRecording().toImage(s.toInt(), s.toInt());
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  final d = BitmapDescriptor.bytes(bytes!.buffer.asUint8List(), width: 50, height: 50);   // update 839 (owner: car a little bigger and more visible): shown at 50 instead of 40
  _icons[key] = d;
  return d;
}

/// Markers and lines for what the page asked to show (pins: pickup/from = A, flag/to = B, car).
Future<(Set<Marker>, Set<Polyline>, List<LatLng>)> buildScene(Map<String, dynamic> m) async {
  final pins = (m['pins'] is List ? m['pins'] as List : const []).whereType<Map>().toList();
  final mk = <Marker>{};
  final all = <LatLng>[];
  var i = 0;
  for (final p in pins) {
    final pos = LatLng(GBridge._num(p['lat'], 0), GBridge._num(p['lng'], 0));
    all.add(pos);
    final k = '${p['kind'] ?? ''}';
    if (k == 'label') {   // update 470
      mk.add(Marker(markerId: MarkerId('p${i++}'), position: pos, icon: await _label('${p['text'] ?? ''}', p['dark'] == true), anchor: const Offset(0.5, 1.0), zIndex: 4.0));
      continue;
    }
    final BitmapDescriptor ic;
    if (k == 'car') {
      ic = await _veh('car');
    } else if (k == 'bike') {   // update 459: bike rides show a motorbike (owner, 30 Nov 2026)
      ic = await _veh('bike');
    } else if (k == 'pickup' || k == 'from') {
      ic = await _dot('a', _ink, text: 'A');
    } else if (k == 'flag' || k == 'to') {
      ic = await _dot('b', _red, text: 'B');
    } else {
      ic = await _dot('p', _red, text: '•', size: 26);
    }
    final mine = (k == 'car' || k == 'bike') && !mk.any((x) => x.markerId.value == 'car');   // update jrk2: the car keeps its name when other pins come and go
    mk.add(Marker(markerId: MarkerId(mine ? 'car' : 'p${i++}'), position: pos, icon: ic, anchor: const Offset(0.5, 0.5), zIndex: k == 'car' || k == 'bike' ? 3.0 : 1.0, rotation: (k == 'car' || k == 'bike') && p['rot'] != null ? GBridge._num(p['rot'], 0) : 0, flat: k == 'car' || k == 'bike'));
  }
  final ls = <Polyline>{};
  var j = 0;
  for (final l in (m['grey'] is List ? m['grey'] as List : const [])) {   // update 466: the part already driven
    final pts = (l is List ? l : const []).whereType<List>().where((p) => p.length >= 2).map((p) => LatLng(GBridge._num(p[0], 0), GBridge._num(p[1], 0))).toList();
    if (pts.length < 2) continue;
    ls.add(Polyline(polylineId: PolylineId('g${j++}'), points: pts, color: const Color(0xFF9AA4AE), width: 5, zIndex: 0, jointType: JointType.round, startCap: Cap.roundCap, endCap: Cap.roundCap));
  }
  for (final l in (m['dots'] is List ? m['dots'] as List : const [])) {   // update 470: dotted walk to the exact pin
    final pts = (l is List ? l : const []).whereType<List>().where((p) => p.length >= 2).map((p) => LatLng(GBridge._num(p[0], 0), GBridge._num(p[1], 0))).toList();
    if (pts.length < 2) continue;
    ls.add(Polyline(polylineId: PolylineId('d${j++}'), points: pts, color: _ink, width: 4, zIndex: 2, patterns: [PatternItem.dot, PatternItem.gap(10)]));
  }
  for (final l in (m['lines'] is List ? m['lines'] as List : const [])) {
    final pts = (l is List ? l : const []).whereType<List>().where((p) => p.length >= 2).map((p) => LatLng(GBridge._num(p[0], 0), GBridge._num(p[1], 0))).toList();
    if (pts.length < 2) continue;
    all.addAll(pts);
    ls.add(Polyline(polylineId: PolylineId('l${j++}'), points: pts, color: _red, width: 6, zIndex: 1, jointType: JointType.round, startCap: Cap.roundCap, endCap: Cap.roundCap));
  }
  return (mk, ls, all);
}

Future<void> fitCamera(GoogleMapController c, List<LatLng> all) async {
  if (all.isEmpty) return;
  if (all.length == 1) {
    await c.animateCamera(CameraUpdate.newLatLngZoom(all.first, 15));
    return;
  }
  var s0 = all.first.latitude, n0 = s0, w0 = all.first.longitude, e0 = w0;
  for (final p in all) {
    s0 = math.min(s0, p.latitude); n0 = math.max(n0, p.latitude);
    w0 = math.min(w0, p.longitude); e0 = math.max(e0, p.longitude);
  }
  if ((n0 - s0).abs() < 0.0005 && (e0 - w0).abs() < 0.0005) {
    await c.animateCamera(CameraUpdate.newLatLngZoom(all.first, 16));
    return;
  }
  try {
    await c.animateCamera(CameraUpdate.newLatLngBounds(LatLngBounds(southwest: LatLng(s0, w0), northeast: LatLng(n0, e0)), 30));   // update 475: closer fit
  } catch (_) {}
}

/// Lets taps through to Google's map underneath, except where the page has its sheet, buttons and cards.
class HitFilter extends SingleChildRenderObjectWidget {
  const HitFilter({super.key, required this.rects, required this.on, super.child});
  final List<Rect> rects;
  final bool on;
  @override
  RenderHitFilter createRenderObject(BuildContext context) => RenderHitFilter(rects, on);
  @override
  void updateRenderObject(BuildContext context, RenderHitFilter r) { r..rects = rects..on = on; }
}

class RenderHitFilter extends RenderProxyBox {
  RenderHitFilter(this.rects, this.on);
  List<Rect> rects;
  bool on;
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (on && !rects.any((r) => r.inflate(2).contains(position))) return false;
    return super.hitTest(result, position: position);
  }
}

/// Google's map under the whole app: draws what the page asks for and tells the page where the map was moved to.
class BaseMap extends StatefulWidget {
  const BaseMap({super.key, required this.bridge, this.start});
  final GBridge bridge;
  final CameraPosition? start;   // update ntm1: where the map opens
  @override
  State<BaseMap> createState() => BaseMapState();
}

class BaseMapState extends State<BaseMap> {
  GoogleMapController? c;
  Set<Marker> markers = {};
  Set<Polyline> lines = {};
  late CameraPosition pos = widget.start ?? const CameraPosition(target: LatLng(34.0086, 71.5249), zoom: 15);
  Map<String, dynamic>? pending;
  StreamSubscription<Map<String, dynamic>>? sub;
  int ver = 0;

  @override
  void initState() {
    super.initState();
    widget.bridge.scene.addListener(_scene);
    widget.bridge.night.addListener(_night);
    sub = widget.bridge._cam.stream.listen(_cmd);
    _gpsSub = widget.bridge.gps.stream.listen(_gps);
    WidgetsBinding.instance.addTimingsCallback(_frames);
    if (widget.bridge.scene.value.isNotEmpty) _scene();   // update 580: a map opened again draws what the page already sent
  }

  @override
  void dispose() {
    _glide?.cancel(); _labelT?.cancel(); _gpsSub?.cancel();   // update jrk2 / jrk3
    WidgetsBinding.instance.removeTimingsCallback(_frames);
    widget.bridge.scene.removeListener(_scene);
    widget.bridge.night.removeListener(_night);
    sub?.cancel();
    super.dispose();
  }

  void _night() { if (mounted) setState(() {}); }

  // update jrk2 / jrk3 (owner 30 Dec 2026: "trip movement slow, jerks"): one steady glide for the car AND the camera, 20 to 60 small steps a
  // second, whatever the phone can draw. A step goes straight to the map: the screen (map + page) is not rebuilt.
  final Glide _g = Glide(() => DateTime.now().millisecondsSinceEpoch);
  Timer? _glide;
  bool _busy = false;            // the phone is still drawing the last step: skip this one (slower phones get fewer steps, never a queue)
  bool _ours = false;            // the camera moves because of the glide, not a finger: the page is not told about every step
  int _fingers = 0, _handUntil = 0;
  Marker? _car;                  // the car as shown now
  final Pace _pace = Pace();
  int _gpsAt = 0;                // last good reading straight from the phone's GPS
  StreamSubscription<Map<Object?, Object?>>? _gpsSub;
  Polyline? _done;               // the part already driven (grey), drawn here: the page's own copy made every road line redraw every 3 seconds
  bool _doneOn = false;
  double _doneS = 0;
  Timer? _labelT;
  static int _ms() => DateTime.now().millisecondsSinceEpoch;
  bool get _live => _ms() - _gpsAt < 3500;

  void _gps(Map<Object?, Object?> m) {
    final la = GBridge._num(m['lat'], 0), lo = GBridge._num(m['lng'], 0), acc = GBridge._num(m['acc'], 999);
    if (la == 0 || lo == 0 || acc > 60 || m['mock'] == true || _car == null) return;   // a rough or fake reading: the page decides, as before
    _gpsAt = _ms();
    final sp = m['spd'] == null ? null : GBridge._num(m['spd'], 0), co = m['brg'] == null ? null : GBridge._num(m['brg'], 0);
    if (_g.aim(la, lo, speed: sp, course: co, age: GBridge._num(m['age'], 0).round())) _run();
  }

  void _frames(List<ui.FrameTiming> l) {
    if (_glide == null) return;
    for (final x in l) { _pace.frame((x.buildDuration + x.rasterDuration).inMicroseconds / 1000); }
  }

  /** The road the car drives on: the first red line that passes the car. The red warning ring is not a road. */
  void _road(Set<Polyline> ls) {
    final at = _car?.position; Road? best;
    for (final l in ls) {
      if (!l.polylineId.value.startsWith('l') || l.points.length < 2) continue;
      final a = l.points.first, b = l.points.last;
      if (l.points.length > 30 && metres(a.latitude, a.longitude, b.latitude, b.longitude) < 2) continue;
      final o = _g.road;
      final rd = o != null && _samePts(o, l.points) ? o : Road([for (final p in l.points) (p.latitude, p.longitude)]);
      if (at == null || rd.near(at.latitude, at.longitude).$2 < 60) { best = rd; break; }
    }
    if (!identical(best, _g.road)) { _g.setRoad(best); _doneS = 0; }
  }
  static bool _samePts(Road r, List<LatLng> p) {
    if (r.pts.length != p.length) return false;
    for (var i = 0; i < p.length; i++) { if (r.pts[i].$1 != p[i].latitude || r.pts[i].$2 != p[i].longitude) return false; }
    return true;
  }

  /** The grey line grows behind the car: only this one line is sent to the map, about every 2 seconds. */
  void _drawDone(GoogleMapController ctl) {
    final rd = _g.road, d = _g.driven;
    if (rd == null || d == null || (d - _doneS).abs() < 12) return;
    final p = <LatLng>[];
    for (var i = 0; i < rd.pts.length && rd.cum[i] < d; i++) { p.add(LatLng(rd.pts[i].$1, rd.pts[i].$2)); }
    final e = rd.at(d); p.add(LatLng(e.$1, e.$2));
    if (p.length < 2) return;
    _doneS = d;
    final was = _done, now = Polyline(polylineId: const PolylineId('done'), points: p, color: const Color(0xFF9AA4AE), width: 6, zIndex: 2, jointType: JointType.round, startCap: Cap.roundCap, endCap: Cap.roundCap);
    _done = now;
    GoogleMapsFlutterPlatform.instance.updatePolylines(PolylineUpdates.from(_doneOn && was != null ? {was} : <Polyline>{}, {now}), mapId: ctl.mapId).catchError((_) {});
    _doneOn = true;
  }
  void _dropDone() {
    final was = _done, ctl = c; _done = null; _doneS = 0;
    if (_doneOn && was != null && ctl != null) GoogleMapsFlutterPlatform.instance.updatePolylines(PolylineUpdates.from({was}, <Polyline>{}), mapId: ctl.mapId).catchError((_) {});
    _doneOn = false;
  }

  /** Used only by the automatic check: every place shown on the map. */
  static void Function(LatLng, int)? stepSeen;

  bool get _hand => _fingers > 0 || DateTime.now().millisecondsSinceEpoch < _handUntil;
  void _run() { if (_glide == null && !_busy) _glide = Timer(Duration.zero, _step); }   // one step at a time; the next is planned when this one is done

  Future<void> _step() async {
    final ctl = c;
    if (!mounted || ctl == null || !_g.has) { _glide = null; return; }
    _busy = true;
    final last = _g.done, sw = Stopwatch()..start();
    try {
      final work = <Future<void>>[];
      final was = _car, q = _g.place, p = LatLng(q.$1, q.$2);
      if (was != null && was.position != p) {
        final next = was.copyWith(positionParam: p);
        _car = next;
        work.add(GoogleMapsFlutterPlatform.instance.updateMarkers(MarkerUpdates.from({was}, {next}), mapId: ctl.mapId));
      }
      if (_g.follow) {
        _ours = true;
        final v = _g.camera();
        work.add(ctl.moveCamera(CameraUpdate.newCameraPosition(CameraPosition(target: LatLng(v.lat, v.lng), zoom: v.zoom, bearing: v.bearing, tilt: v.tilt))));
      }
      _drawDone(ctl);
      stepSeen?.call(p, _pace.rest);
      await Future.wait(work);
    } catch (_) { /* the map is closing */ } finally { _busy = false; }
    final took = sw.elapsedMilliseconds; _pace.took(took);
    if (!mounted || !_g.has) { _glide = null; return; }
    if (!(last && _g.done)) {
      _glide = Timer(Duration(milliseconds: math.max(1, _pace.rest - took)), _step);
    } else {
      _glide = null;
      if (_ours) Timer(const Duration(milliseconds: 250), () { if (mounted && _glide == null && _ours) { _ours = false; _idle(); } });
    }
  }

  /** The camera is needed for something else (whole route, pick-up, drop, a finger on the map). */
  void _unfollow() { _g.unfollow(); _ours = false; }

  Future<void> _scene() async {
    final v = ++ver;
    final m = widget.bridge.scene.value;
    final (mk, ls0, _) = await buildScene(m);
    if (!mounted || v != ver) return;
    Marker? next;
    for (final x in mk) { if (x.markerId.value == 'car') { next = x; break; } }
    // jrk3: the page's own "already driven" line (it ends at the car) is left out; it is drawn here, growing with the car
    final cp = next?.position;
    final ls = cp == null ? ls0 : ls0.where((l) => !(l.polylineId.value.startsWith('g') && metres(l.points.last.latitude, l.points.last.longitude, cp.latitude, cp.longitude) < 60)).toSet();
    // update 580: the route lines are kept when they did not change (only the car moved)
    final same = ls.length == lines.length && ls.containsAll(lines);
    final was = _car;
    if (next == null) {   // no car on this map
      _labelT?.cancel(); _car = null; _g.clear(); _g.setRoad(null); _dropDone(); _ours = false; _glide?.cancel(); _glide = null;
      setState(() { markers = mk; if (!same) lines = ls; });
      return;
    }
    final to = next.position, glide = was != null && _g.has && metres(was.position.latitude, was.position.longitude, to.latitude, to.longitude) < Glide.jump;
    final car = glide ? next.copyWith(positionParam: was.position) : next;
    final rest = mk.where((x) => x.markerId.value != 'car').toSet();
    final oldRest = markers.where((x) => x.markerId.value != 'car').toSet();
    // only the car moved: the screen is not rebuilt at all
    final still = glide && same && was.copyWith(positionParam: to) == next && rest.length == oldRest.length && rest.containsAll(oldRest);
    _labelT?.cancel();
    void draw() { if (!mounted) return; final now = _car; setState(() { markers = {...rest, glide && now != null ? car.copyWith(positionParam: now.position) : car}; if (!same) lines = ls; }); if (!glide) _car = car; else if (now != null) _car = car.copyWith(positionParam: now.position); }
    if (!still) {
      // the page takes the turn arrow off and puts it back a second later on every refresh: wait for it instead of blinking
      if (glide && same && rest.length < oldRest.length && oldRest.containsAll(rest) && oldRest.difference(rest).every((x) => x.zIndex == 4.0)) { _labelT = Timer(const Duration(milliseconds: 1600), draw); } else { draw(); }
    }
    final rd = _g.road; _road(ls); if (!identical(rd, _g.road)) _dropDone();
    if (!glide) { _g.clear(); if (_g.aim(to.latitude, to.longitude)) _run(); }
    else if (!_live && _g.aim(to.latitude, to.longitude)) _run();
  }

  Future<void> _cmd(Map<String, dynamic> m) async {
    final ctl = c;
    if (m['bearing'] == null) _handUntil = 0;   // a map button was pressed: following may go on
    if (ctl == null) { pending = m; return; }
    if (m['cmd'] == 'camera') {
      final t = LatLng(GBridge._num(m['lat'], 34.0086), GBridge._num(m['lng'], 71.5249));
      final z = GBridge._num(m['zoom'], 0);
      // update 489: turn-by-turn turns the map with the bike (bearing) and tilts it a little
      if (m['bearing'] != null) {
        if (_hand) return;   // the rider is looking around on the map
        final zoom = z > 0 ? z : pos.zoom, turn = GBridge._num(m['bearing'], 0), tilt = GBridge._num(m['tilt'], 0).clamp(0, 45).toDouble();
        final live = _live && _g.has;   // the place comes from the phone's GPS; the page only says how to look at it
        if (live) _g.view(bearing: turn, zoom: zoom, tilt: tilt);
        if (live || _g.aim(t.latitude, t.longitude, bearing: turn, zoom: zoom, tilt: tilt)) {
          if (!_g.follow) _g.start(View3(pos.target.latitude, pos.target.longitude, pos.zoom, pos.bearing, pos.tilt));
          _run();
        }
      } else {
        _unfollow();
        await ctl.animateCamera(z > 0 ? CameraUpdate.newLatLngZoom(t, z) : CameraUpdate.newLatLng(t));
      }
    } else {
      final pts = (m['points'] is List ? m['points'] as List : const []).whereType<List>().where((p) => p.length >= 2)
          .map((p) => LatLng(GBridge._num(p[0], 0), GBridge._num(p[1], 0))).toList();
      _unfollow();   // update jrk2
      await fitCamera(ctl, pts);
    }
  }

  void _lift() { _fingers = math.max(0, _fingers - 1); if (_fingers == 0) _handUntil = DateTime.now().millisecondsSinceEpoch + 8000; }

  void _idle() => widget.bridge._js('window.ZD && ZD.gm && ZD.gm._idle(${pos.target.latitude}, ${pos.target.longitude}, ${pos.zoom})');

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<EdgeInsets>(
      valueListenable: widget.bridge.insets,
      // update jrk2: a finger on the map stops the following at once; it goes on 8 seconds after the finger is lifted
      builder: (_, pad, __) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) { _fingers++; _unfollow(); },
        onPointerUp: (_) => _lift(),
        onPointerCancel: (_) => _lift(),
        child: GoogleMap(
        initialCameraPosition: pos,
        padding: pad,
        myLocationEnabled: _car == null,   // update jrk2: with the car on the map Google's blue dot is hidden (it moved apart from the car: two marks)
        buildingsEnabled: false,   // update jrk2: no 3D buildings, lighter for the phone
        trafficEnabled: true,   // update 470: traffic colours (free)
        style: widget.bridge.night.value ? _nightStyle : null,   // update 489: night map
        myLocationButtonEnabled: false,
        zoomControlsEnabled: false,
        mapToolbarEnabled: false,
        compassEnabled: false,
        rotateGesturesEnabled: false,
        tiltGesturesEnabled: false,
        markers: markers,
        polylines: lines,
        onMapCreated: (ctl) {
          c = ctl; _doneOn = false; _doneS = 0;
          final p = pending;
          pending = null;
          if (p != null) _cmd(p);
          _idle();
        },
        onCameraMoveStarted: () { if (!_ours) widget.bridge._js('window.ZD && ZD.gm && ZD.gm._moving()'); },
        onCameraMove: (p) => pos = p,
        onCameraIdle: () { if (!_ours) _idle(); },
      )),
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin();
  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(40, 52), painter: _PinPainter());
}

class _PinPainter extends CustomPainter {
  @override
  void paint(Canvas c, Size s) {
    final p = Path()
      ..moveTo(s.width / 2, s.height)
      ..cubicTo(s.width / 2, s.height, 0, s.height * 0.62, 0, s.width / 2)
      ..arcToPoint(Offset(s.width, s.width / 2), radius: Radius.circular(s.width / 2))
      ..cubicTo(s.width, s.height * 0.62, s.width / 2, s.height, s.width / 2, s.height)
      ..close();
    c.drawShadow(p, Colors.black, 3, false);
    c.drawPath(p, Paint()..color = _red);
    c.drawCircle(Offset(s.width / 2, s.width / 2), 7, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

Widget _roundBtn(IconData i, VoidCallback onTap, {String label = ''}) => Material(
      color: _red,
      shape: const CircleBorder(),
      elevation: 3,
      child: InkWell(customBorder: const CircleBorder(), onTap: onTap, child: SizedBox(width: 46, height: 46, child: Icon(i, color: Colors.white, semanticLabel: label))),
    );

Widget _chip(String t) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(18)),
      child: Text(t, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13)),
    );

ButtonStyle _primary() => FilledButton.styleFrom(backgroundColor: _red, minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700));
ButtonStyle _ghost() => FilledButton.styleFrom(backgroundColor: const Color(0xFFF2F1EE), foregroundColor: _ink, minimumSize: const Size.fromHeight(52),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)), textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700));

// ------------------------------------------------------------------ choose a place under the pin
class PickScreen extends StatefulWidget {
  const PickScreen({super.key, required this.bridge, required this.id, required this.title, required this.start});
  final GBridge bridge;
  final int id;
  final String title;
  final LatLng start;
  @override
  State<PickScreen> createState() => _PickScreenState();
}

class _PickScreenState extends State<PickScreen> {
  static const double cardH = 178;
  late LatLng center = widget.start;
  String name = '';
  String sub = '';
  bool looking = true;
  StreamSubscription<Map<String, dynamic>>? sub0;
  Timer? wait;
  // update 586 (owner, 4 Dec 2026): icons of our own places and boundaries near the pin, so customers recognise them next time
  Set<Marker> pins = {};
  String _pinKey = '';
  Future<void> _pins(dynamic raw) async {
    if (raw is! List) return;
    final key = jsonEncode(raw);
    if (key == _pinKey) return;
    _pinKey = key;
    final out = <Marker>{};
    var i = 0;
    for (final q in raw.whereType<List>()) {
      if (q.length < 4) continue;
      final pos = LatLng(GBridge._num(q[0], 0), GBridge._num(q[1], 0));
      out.add(Marker(markerId: MarkerId('i${i++}'), position: pos, icon: await _label('${q[2]} ${q[3]}', false), anchor: const Offset(0.5, 1.0), zIndex: 1, consumeTapEvents: true));
      if (i >= 60) break;
    }
    if (mounted && key == _pinKey) setState(() { pins = out; });
  }

  @override
  void initState() {
    super.initState();
    sub0 = widget.bridge._addr.stream.listen((m) {
      if ((m['id'] as num?)?.toInt() == widget.id) _pins(m['pins']);
      if ((m['id'] as num?)?.toInt() != widget.id || !mounted) return;
      final la = GBridge._num(m['lat'], 0), lo = GBridge._num(m['lng'], 0);
      if ((la - center.latitude).abs() > 0.0002 || (lo - center.longitude).abs() > 0.0002) return; // an older answer
      setState(() {
        name = '${m['name'] ?? ''}'.trim();
        sub = '${m['sub'] ?? ''}'.trim();
        if (name.isEmpty) name = 'Pinned location';
        looking = false;
      });
    });
  }

  @override
  void dispose() {
    sub0?.cancel();
    wait?.cancel();
    super.dispose();
  }

  void _idle() {
    wait?.cancel();
    wait = Timer(const Duration(milliseconds: 250), () => widget.bridge.askAddress(widget.id, center));
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.title.toLowerCase();
    return Scaffold(
      body: Stack(children: [
        GoogleMap(
          initialCameraPosition: CameraPosition(target: widget.start, zoom: 17),
          markers: pins,   // update 586
          padding: const EdgeInsets.only(bottom: cardH, top: 64),
          myLocationEnabled: true,
          myLocationButtonEnabled: true,
          zoomControlsEnabled: false,
          mapToolbarEnabled: false,
          compassEnabled: false,
          onMapCreated: (_) => _idle(),
          onCameraMoveStarted: () => setState(() { looking = true; }),
          onCameraMove: (p) => center = p.target,
          onCameraIdle: _idle,
        ),
        Positioned(left: 0, right: 0, top: 64, bottom: cardH,
            child: IgnorePointer(child: Center(child: Transform.translate(offset: const Offset(0, -26), child: const _Pin())))),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Column(children: [
              Row(children: [
                _roundBtn(Icons.arrow_back, () => Navigator.of(context).pop(), label: 'Back'),
                const SizedBox(width: 8),
                Expanded(
                  child: Material(
                    color: Colors.white,
                    elevation: 3,
                    borderRadius: BorderRadius.circular(23),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(23),
                      onTap: () => Navigator.of(context).pop(<String, dynamic>{'search': true}),
                      child: const SizedBox(height: 46, child: Row(children: [
                        SizedBox(width: 14), Icon(Icons.search, color: Color(0xFF5F6368)), SizedBox(width: 8),
                        Text('Search a place', style: TextStyle(color: Color(0xFF5F6368), fontSize: 15)),
                      ])),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              _chip('Move the map to set the $label'),
            ]),
          ),
        ),
        Positioned(
          left: 0, right: 0, bottom: 0, height: cardH,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 14, offset: Offset(0, -4))]),
            child: SafeArea(
              top: false,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.title, style: const TextStyle(fontSize: 12.5, color: Color(0xFF5F6368))),
                const SizedBox(height: 2),
                Text(looking ? 'Finding the address…' : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: _ink)),
                Text(looking ? ' ' : sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xFF5F6368))),
                const Spacer(),
                FilledButton(
                  style: _primary(),
                  onPressed: looking ? null : () => Navigator.of(context).pop(<String, dynamic>{'lat': center.latitude, 'lng': center.longitude, 'name': name, 'sub': sub}),
                  child: Text('Confirm $label'),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ live trip / request on the map
class TrackScreen extends StatefulWidget {
  const TrackScreen({super.key, required this.bridge, required this.first});
  final GBridge bridge;
  final Map<String, dynamic> first;
  @override
  State<TrackScreen> createState() => _TrackScreenState();
}

class _TrackScreenState extends State<TrackScreen> {
  GoogleMapController? map;
  StreamSubscription<Map<String, dynamic>>? sub;
  Map<String, dynamic> s = {};
  Set<Marker> markers = {};
  Set<Polyline> lines = {};
  int pinCount = -1;

  @override
  void initState() {
    super.initState();
    sub = widget.bridge._updates.stream.listen(_apply);
    _apply(widget.first);
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  List<LatLng> _pts(dynamic l) => (l is List ? l : const [])
      .whereType<List>()
      .where((p) => p.length >= 2)
      .map((p) => LatLng(GBridge._num(p[0], 0), GBridge._num(p[1], 0)))
      .toList();

  Future<void> _apply(Map<String, dynamic> m) async {
    final pins = (m['pins'] is List ? m['pins'] as List : const []).whereType<Map>().toList();
    final mk = <Marker>{};
    var i = 0;
    final all = <LatLng>[];
    for (final p in pins) {
      final pos = LatLng(GBridge._num(p['lat'], 0), GBridge._num(p['lng'], 0));
      all.add(pos);
      final k = '${p['kind'] ?? ''}';
      if (k == 'label') {   // update 470
        mk.add(Marker(markerId: MarkerId('p${i++}'), position: pos, icon: await _label('${p['text'] ?? ''}', p['dark'] == true), anchor: const Offset(0.5, 1.0), zIndex: 4.0));
        continue;
      }
      final BitmapDescriptor ic;
      if (k == 'car') {
        ic = await _veh('car');
      } else if (k == 'bike') {   // update 459
        ic = await _veh('bike');
      } else if (k == 'pickup' || k == 'from') {
        ic = await _dot('a', _ink, text: 'A');
      } else if (k == 'flag' || k == 'to') {
        ic = await _dot('b', _red, text: 'B');
      } else {
        ic = await _dot('p', _red, text: '•', size: 26);
      }
      mk.add(Marker(markerId: MarkerId('p${i++}'), position: pos, icon: ic, anchor: const Offset(0.5, 0.5), zIndex: k == 'car' || k == 'bike' ? 3.0 : 1.0, rotation: (k == 'car' || k == 'bike') && p['rot'] != null ? GBridge._num(p['rot'], 0) : 0, flat: k == 'car' || k == 'bike'));
    }
    final ls = <Polyline>{};
    var j = 0;
    for (final l in (m['grey'] is List ? m['grey'] as List : const [])) {   // update 466
      final pts = _pts(l);
      if (pts.length < 2) continue;
      ls.add(Polyline(polylineId: PolylineId('g${j++}'), points: pts, color: const Color(0xFF9AA4AE), width: 5, zIndex: 0, jointType: JointType.round, startCap: Cap.roundCap, endCap: Cap.roundCap));
    }
    for (final l in (m['dots'] is List ? m['dots'] as List : const [])) {   // update 470: dotted walk to the exact pin
      final pts = (l is List ? l : const []).whereType<List>().where((p) => p.length >= 2).map((p) => LatLng(GBridge._num(p[0], 0), GBridge._num(p[1], 0))).toList();
      if (pts.length < 2) continue;
      ls.add(Polyline(polylineId: PolylineId('d${j++}'), points: pts, color: _ink, width: 4, zIndex: 2, patterns: [PatternItem.dot, PatternItem.gap(10)]));
    }
    for (final l in (m['lines'] is List ? m['lines'] as List : const [])) {
      final pts = _pts(l);
      if (pts.length < 2) continue;
      all.addAll(pts);
      ls.add(Polyline(polylineId: PolylineId('l${j++}'), points: pts, color: _red, width: 6, zIndex: 1, jointType: JointType.round, startCap: Cap.roundCap, endCap: Cap.roundCap));
    }
    if (!mounted) return;
    setState(() { s = m; markers = mk; lines = ls; });
    if (pins.length != pinCount && all.isNotEmpty) {
      pinCount = pins.length;
      _fit(all);
    }
  }

  Future<void> _fit(List<LatLng> all) async {
    final c = map;
    if (c == null) return;
    if (all.length == 1) {
      await c.animateCamera(CameraUpdate.newLatLngZoom(all.first, 15));
      return;
    }
    var s0 = all.first.latitude, n0 = s0, w0 = all.first.longitude, e0 = w0;
    for (final p in all) {
      s0 = math.min(s0, p.latitude); n0 = math.max(n0, p.latitude);
      w0 = math.min(w0, p.longitude); e0 = math.max(e0, p.longitude);
    }
    if ((n0 - s0).abs() < 0.0005 && (e0 - w0).abs() < 0.0005) {
      await c.animateCamera(CameraUpdate.newLatLngZoom(all.first, 16));
      return;
    }
    try {
      await c.animateCamera(CameraUpdate.newLatLngBounds(LatLngBounds(southwest: LatLng(s0, w0), northeast: LatLng(n0, e0)), 70));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final buttons = (s['buttons'] is List ? s['buttons'] as List : const []).map((b) => '$b').where((b) => b.trim().isNotEmpty).take(1).toList();
    final chip = '${s['chip'] ?? ''}'.trim();
    final title = '${s['title'] ?? 'Map'}'.trim();
    final subtitle = '${s['sub'] ?? ''}'.trim();
    return Scaffold(
      body: Stack(children: [
        GoogleMap(
          initialCameraPosition: CameraPosition(target: markers.isNotEmpty ? markers.first.position : const LatLng(34.0086, 71.5249), zoom: 14),
          padding: const EdgeInsets.only(bottom: 150, top: 110),
          myLocationEnabled: true,
          trafficEnabled: true,   // update 470
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
          mapToolbarEnabled: false,
          compassEnabled: false,
          markers: markers,
          polylines: lines,
          onMapCreated: (c) {
            map = c;
            final all = [...markers.map((m) => m.position), ...lines.expand((l) => l.points)];
            if (all.isNotEmpty) Future.delayed(const Duration(milliseconds: 300), () => _fit(all));
          },
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Column(children: [
              Row(children: [
                _roundBtn(Icons.arrow_back, () => Navigator.of(context).pop(), label: 'Back'),
                const SizedBox(width: 8),
                Expanded(
                  child: Container(
                    height: 46,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(23), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6)]),
                    child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: _ink)),
                  ),
                ),
              ]),
              if (chip.isNotEmpty) ...[const SizedBox(height: 10), _chip(chip)],
            ]),
          ),
        ),
        Positioned(
          left: 0, right: 0, bottom: 0,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
                boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 14, offset: Offset(0, -4))]),
            child: SafeArea(
              top: false,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (subtitle.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: _ink))),
                Row(children: [
                  Expanded(child: FilledButton(style: buttons.isEmpty ? _primary() : _ghost(), onPressed: () => Navigator.of(context).pop(), child: const Text('Back'))),
                  if (buttons.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(child: FilledButton(style: _primary(), onPressed: () => Navigator.of(context).pop(0), child: Text(buttons.first, maxLines: 1, overflow: TextOverflow.ellipsis))),
                  ],
                ]),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

// update 489: night map for turn-by-turn; update 836d (owner, 13 Dec 2026: "make it grey", "dark grey"): dark grey instead of blue, roads and names easy to read, no shop icons
const String _nightStyle = '[{"elementType":"geometry","stylers":[{"color":"#2f3134"}]},{"elementType":"labels.icon","stylers":[{"visibility":"off"}]},{"elementType":"labels.text.fill","stylers":[{"color":"#c4c7cc"}]},{"elementType":"labels.text.stroke","stylers":[{"color":"#2f3134"}]},{"featureType":"administrative","elementType":"geometry","stylers":[{"color":"#5a5e64"}]},{"featureType":"landscape.man_made","elementType":"geometry","stylers":[{"color":"#35383c"}]},{"featureType":"poi","stylers":[{"visibility":"off"}]},{"featureType":"poi.park","stylers":[{"visibility":"on"}]},{"featureType":"poi.park","elementType":"geometry","stylers":[{"color":"#33403a"}]},{"featureType":"poi.park","elementType":"labels","stylers":[{"visibility":"off"}]},{"featureType":"road","elementType":"geometry","stylers":[{"color":"#55595f"}]},{"featureType":"road.arterial","elementType":"geometry","stylers":[{"color":"#62666c"}]},{"featureType":"road.highway","elementType":"geometry","stylers":[{"color":"#7a7e85"}]},{"featureType":"road","elementType":"labels.text.fill","stylers":[{"color":"#d2d5d9"}]},{"featureType":"transit","stylers":[{"visibility":"off"}]},{"featureType":"water","elementType":"geometry","stylers":[{"color":"#1f2328"}]},{"featureType":"water","elementType":"labels.text.fill","stylers":[{"color":"#8a9099"}]}]';
