// update ctv1 (owner, 30 Dec 2026: "similar customers app"): the customer's ride screens drawn by the phone itself instead of a web
// page — same look, words and server calls as rides/passenger.js onTrip() and done(). The web page stays open underneath and takes
// over for anything rare or sensitive (Message, Safety, SOS, Share Trip, rider reviews, complaints, shared and scheduled rides).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

const _red = Color(0xFFC8102E), _good = Color(0xFF1F7A4D), _ink = Color(0xFF101828), _soft = Color(0xFF667085), _line = Color(0xFFE3E6E9);
const _quick = ["I'm Coming", "I'm at the Gate", 'Please Wait 2 Min'];   // QUICK_T in passenger.js

class CApi {
  CApi(this.base, this.tok, [this.perf]);
  final String base, tok;
  final void Function(String k, int ms, String x)? perf;   // speed meter: timings only
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 12)..idleTimeout = const Duration(seconds: 60);
  static Future<dynamic> Function(String m, String path, Map<String, dynamic>? body)? fake;   // tests only: a stand-in server
  Future<dynamic> call(String m, String path, [Map<String, dynamic>? body]) async {
    if (fake != null) return fake!(m, path, body);
    final sw = Stopwatch()..start(); int code = 0;
    try {
      final rq = await _http.openUrl(m, Uri.parse(base + path));
      rq.headers.set('Accept', 'application/json');
      rq.headers.set('Authorization', 'Bearer $tok');
      if (body != null) { rq.headers.contentType = ContentType.json; rq.write(jsonEncode(body)); }
      final rs = await rq.close().timeout(const Duration(seconds: 20));
      code = rs.statusCode;
      final txt = await rs.transform(utf8.decoder).join();
      Map j; try { j = jsonDecode(txt) as Map; } catch (_) { throw CErr('Something Went Wrong', rs.statusCode); }
      if (j['ok'] != true) throw CErr((j['error'] ?? 'Something Went Wrong').toString(), rs.statusCode);
      return j['data'];
    } finally { perf?.call('api', sw.elapsedMilliseconds, '$m ${path.replaceAll(RegExp(r'\d+'), '#')} ${code == 0 ? 'fail' : code}'); }
  }

  // update fst1: the fast trip check (/rides/tq.php) — a short fingerprint of the trip; null = not offered or any problem (normal call then)
  String fastUrl = '';
  Future<Map<String, dynamic>?> fast(Object id) async {
    if (fake != null) { try { final r = await fake!('GET', '/__fast/$id', null); return r is Map && r['v'] != null ? Map<String, dynamic>.from(r) : null; } catch (_) { return null; } }
    if (fastUrl.isEmpty) return null;
    final sw = Stopwatch()..start(); int code = 0;
    try {
      final rq = await _http.getUrl(Uri.parse('$fastUrl?id=$id'));
      rq.headers.set('Accept', 'application/json'); rq.headers.set('Authorization', 'Bearer $tok');
      final rs = await rq.close().timeout(const Duration(seconds: 8)); code = rs.statusCode;
      final j = jsonDecode(await rs.transform(utf8.decoder).join()) as Map;
      return j['ok'] == true && j['data'] is Map && (j['data'] as Map)['v'] != null ? Map<String, dynamic>.from(j['data'] as Map) : null;
    } catch (_) { return null; } finally { perf?.call('api', sw.elapsedMilliseconds, 'GET /rides/tq.php ${code == 0 ? 'fail' : code}'); }
  }
  void close() { try { _http.close(force: true); } catch (_) {} }
}

class CErr implements Exception { CErr(this.msg, this.status); final String msg; final int status; @override String toString() => msg; }

String _rs(dynamic v) { final n = (num.tryParse('$v') ?? 0).round(); final s = n.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ','); return '${n < 0 ? '-' : ''}Rs $s'; }
num _nn(dynamic v) => num.tryParse('${v ?? 0}') ?? 0;
String _initials(String? n) { final p = (n ?? '').trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList(); return p.isEmpty ? '?' : (p.first[0] + (p.length > 1 ? p.last[0] : '')).toUpperCase(); }
List<LatLng> _decodeLine(String s) {
  final out = <LatLng>[]; int i = 0, lat = 0, lng = 0;
  while (i < s.length) {
    for (var k = 0; k < 2; k++) { int b, sh = 0, r = 0; do { b = s.codeUnitAt(i++) - 63; r |= (b & 0x1f) << sh; sh += 5; } while (b >= 0x20 && i < s.length); final d = (r & 1) != 0 ? ~(r >> 1) : (r >> 1); if (k == 0) { lat += d; } else { lng += d; } }
    out.add(LatLng(lat / 1e5, lng / 1e5));
  }
  return out.where((p) => p.latitude > 20 && p.latitude < 40 && p.longitude > 55 && p.longitude < 80).toList();
}

/// Opened by the page with {cmd:'ctrip', base, tok, trip, msg_seen, rating:{good,bad}, sos, done_ok}; [toPage] runs window.zrCTrip(act, data).
class CTripScreen extends StatefulWidget {
  const CTripScreen({super.key, required this.start, required this.toPage, this.perf});
  final Map<String, dynamic> start;
  final Future<void> Function(String act, [Object? data]) toPage;
  final void Function(String k, int ms, String x)? perf;
  static void testMode() => _CTripState.noMap = true;
  @override
  State<CTripScreen> createState() => _CTripState();
}

class _CTripState extends State<CTripScreen> with WidgetsBindingObserver {
  static bool noMap = false;   // screen pictures in tests: no Google map there
  late final CApi api = CApi(widget.start['base'] as String, widget.start['tok'] as String, widget.perf);
  late Map<String, dynamic> t = Map<String, dynamic>.from(widget.start['trip'] as Map);
  String _fv = ''; int _fullAt = 0;   // update fst1: last fingerprint and when the full trip was last loaded
  String stage = 'trip';   // trip → done
  Timer? _poll, _rot, _cash, _sosT;
  GoogleMapController? _map;
  List<LatLng> _road = const [];
  String _roadKey = '', _fitKey = '';
  int _roadAt = 0, _zoomStep = 0;
  bool details = false, cancelArm = false, busy = false;
  late int msgSeen = _nn(widget.start['msg_seen']).toInt();
  Uint8List? _photo; String _photoUrl = '';
  // rating
  int stars = 5, tip = 0; bool other = false, complain = true, cashOk = false; final tags = <String>{};
  final _note = TextEditingController(), _otherTip = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (t['status'] == 'completed') stage = 'done';
    final t0 = widget.start['t0'];
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.perf?.call('open', t0 is num ? DateTime.now().millisecondsSinceEpoch - t0.toInt() : 0, '${t['status']}'));
    api.fastUrl = '${widget.start['fast'] ?? ''}';
    WidgetsBinding.instance.addObserver(this);
    _startPoll();
    if (stage == 'done') _watchCash();
    _routeSoon(); _loadPhoto();
  }

  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); _poll?.cancel(); _rot?.cancel(); _cash?.cancel(); _sosT?.cancel(); api.close(); _note.dispose(); _otherTip.dispose(); super.dispose(); }

  // battery: nothing runs while the app is not on the screen; back on the screen: one check at once
  void _startPoll() { _poll?.cancel(); _poll = Timer.periodic(const Duration(seconds: 4), (_) => _refresh()); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    if (st == AppLifecycleState.resumed) { _refresh(); _startPoll(); if (stage == 'done' && !cashOk) _watchCash(); }
    else if (st == AppLifecycleState.paused || st == AppLifecycleState.hidden) { _poll?.cancel(); _cash?.cancel(); }
  }

  Map<String, dynamic> get d => Map<String, dynamic>.from((t['driver'] ?? const {}) as Map);
  LatLng? _ll(dynamic a, dynamic b) { final la = num.tryParse('${a ?? ''}'), ln = num.tryParse('${b ?? ''}'); return la == null || ln == null || la == 0 ? null : LatLng(la.toDouble(), ln.toDouble()); }
  LatLng? get car => _ll(d['lat'], d['lng']);

  Future<void> _refresh() async {
    if (busy || stage == 'done') return;
    try {
      // update fst1: the fast check first; the full trip only when something changed (and at least every 30 s)
      final f = await api.fast(t['id']); final now = DateTime.now().millisecondsSinceEpoch;
      if (!mounted) return;
      if (f != null && f['v'] == _fv && now - _fullAt < 30000) {
        final dp = f['driver'];   // the rider moved: move the car only
        if (dp is Map && mounted) { setState(() => t = {...t, 'driver': {...d, 'lat': dp['lat'], 'lng': dp['lng']}}); _routeSoon(); }
        return;
      }
      final v = Map<String, dynamic>.from(await api.call('GET', '/trips/${t['id']}') as Map);
      _fv = f?['v']?.toString() ?? ''; _fullAt = now;
      if (!mounted) return;
      if (v['status'] == 'completed') { if (widget.start['done_ok'] == true) { setState(() { t = v; stage = 'done'; }); _watchCash(); } else { await _leave('done', v); } return; }
      if (v['status'] == 'searching') return _leave('searching', v);
      if (v['status'] == 'cancelled') return _leave('cancelled', v);
      final lm = v['last_msg'] is Map ? Map<String, dynamic>.from(v['last_msg'] as Map) : null;
      // a new message from the rider opens the chat by itself, as on the web screen (not while the cancel question is open)
      if (lm != null && lm['sender'] == 'driver' && _nn(lm['id']) > msgSeen && !cancelArm) { msgSeen = _nn(lm['id']).toInt(); HapticFeedback.mediumImpact(); return _leave('web', 'chat'); }
      setState(() => t = v);
      _routeSoon(); _loadPhoto();
    } catch (e) { if (e is CErr && e.status == 401) _leave('home'); }
  }

  Future<void> _loadPhoto() async {
    if (d['has_photo'] != true && d['has_photo'] != 1) return;
    final k = '${t['id']}'; if (_photoUrl == k) return; _photoUrl = k;
    try { final r = await api.call('GET', '/trips/${t['id']}/rider-photo/photo') as Map; final s = '${r['image'] ?? ''}';
      if (s.startsWith('data:')) { final b = base64Decode(s.substring(s.indexOf(',') + 1)); if (mounted) setState(() => _photo = b); }
    } catch (_) { _photoUrl = ''; }
  }

  // the road from the rider to the customer (then to the drop-off), asked again every 30 s at most, as roadLine() does
  Future<void> _routeSoon() async {
    final c = car, st = t['status'];
    final goal = st == 'started' ? _ll(t['to_lat'], t['to_lng']) : _ll(t['from_lat'], t['from_lng']);
    if (c == null || goal == null) return;
    final k = '${t['id']}:$st', now = DateTime.now().millisecondsSinceEpoch;
    if (k == _roadKey && now - _roadAt < 30000) return;
    _roadKey = k; _roadAt = now;
    try {
      final r = await api.call('POST', '/route', {'from_lat': c.latitude, 'from_lng': c.longitude, 'to_lat': goal.latitude, 'to_lng': goal.longitude, 'vehicle': t['vehicle']}) as Map;
      final p = _decodeLine('${r['geometry'] ?? ''}');
      if (mounted && p.length > 1) setState(() => _road = p);
    } catch (_) {}
    _fit();
  }

  List<LatLng> get _pts => [if (_ll(t['from_lat'], t['from_lng']) != null) _ll(t['from_lat'], t['from_lng'])!, if (t['status'] == 'started' && _ll(t['to_lat'], t['to_lng']) != null) _ll(t['to_lat'], t['to_lng'])!, if (car != null) car!];
  void _fit([bool force = false]) {
    final k = '${t['id']}:${t['status']}:${car != null ? 1 : 0}';
    if (_map == null || (!force && _fitKey == k)) return;
    final pts = _pts; if (pts.isEmpty) return;
    _fitKey = k;
    double s = pts.first.latitude, n = s, w = pts.first.longitude, e = w;
    for (final p in pts) { if (p.latitude < s) s = p.latitude; if (p.latitude > n) n = p.latitude; if (p.longitude < w) w = p.longitude; if (p.longitude > e) e = p.longitude; }
    if (n - s < 0.002) { n += 0.001; s -= 0.001; } if (e - w < 0.002) { e += 0.001; w -= 0.001; }
    _map!.animateCamera(CameraUpdate.newLatLngBounds(LatLngBounds(southwest: LatLng(s, w), northeast: LatLng(n, e)), 56));
  }
  void _zoom() {
    _zoomStep = (_zoomStep + 1) % 3;
    final me = t['status'] == 'started' ? _ll(t['to_lat'], t['to_lng']) : _ll(t['from_lat'], t['from_lng']);
    if (_zoomStep == 1 && car != null) { _map?.animateCamera(CameraUpdate.newLatLngZoom(car!, 17)); _toast('Map View: Rider'); }
    else if (_zoomStep == 2 && me != null) { _map?.animateCamera(CameraUpdate.newLatLngZoom(me, 17)); _toast(t['status'] == 'started' ? 'Map View: Drop-Off' : 'Map View: Me'); }
    else { _fit(true); _toast('Map View: Both'); }
  }

  void _toast(String m) { if (!mounted) return; ScaffoldMessenger.of(context).removeCurrentSnackBar(); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating, duration: const Duration(seconds: 2), margin: EdgeInsets.fromLTRB(16, 0, 16, stage == 'done' ? 84 : 16))); }   // never over the Submit button
  Future<void> _leave(String act, [Object? data]) async { _poll?.cancel(); _rot?.cancel(); _cash?.cancel(); await widget.toPage(act, data); if (mounted) Navigator.of(context).pop(); }
  Future<void> _open(String u) async { try { await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication); } catch (_) {} }

  Future<void> _cancel() async {
    if (!cancelArm) { setState(() => cancelArm = true); return; }
    setState(() => busy = true);
    try { await api.call('POST', '/trips/${t['id']}/cancel', {'reason': 'passenger cancelled'}); _toast('Trip Cancelled'); await _leave('home'); }
    catch (e) { if (e is CErr && (e.status == 409 || e.status == 404)) { await _leave('ended'); return; } _toast(e.toString()); if (mounted) setState(() { busy = false; cancelArm = false; }); }
  }

  void _flash() {
    HapticFeedback.heavyImpact();
    showDialog(context: context, barrierDismissible: true, useSafeArea: false, builder: (c) => GestureDetector(onTap: () => Navigator.pop(c), child: Container(color: _red, alignment: Alignment.center, padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('ZarRide', style: TextStyle(color: Colors.white, fontSize: 64, fontWeight: FontWeight.w900, decoration: TextDecoration.none)),
      const SizedBox(height: 12),
      Text('${d['name'] ?? 'Your Rider'} · ${d['plate'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w700, decoration: TextDecoration.none)),
      const SizedBox(height: 16),
      const Text('Hold Your Phone Up So Your Rider Can See You · Tap to Close', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w400, decoration: TextDecoration.none)),
    ]))));
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: false, child: Scaffold(backgroundColor: Colors.white, body: stage == 'trip' ? _tripView() : _doneView()));

  // ---------- the trip card (onTrip in passenger.js)
  Widget _tripView() {
    final st = t['status'];
    final mins = _nn(st == 'started' ? t['eta_min'] : (t['pickup_min'] ?? t['eta_min'])).toInt();
    final late = t['late'] == true || t['late'] == 1 ? '${t['new_time'] ?? ''}' : '';
    final live = st == 'accepted' || st == 'arrived';
    final near = st == 'arrived' || (st == 'accepted' && mins > 0 && mins <= 2);
    final head = st == 'arrived' ? 'Your Rider Has Arrived' : st == 'started' ? ('${t['arrive_at'] ?? ''}'.isNotEmpty ? 'Estimated Arrival ${t['arrive_at']}' : (mins > 0 ? 'Arriving In $mins Min' : 'Trip in Progress'))
        : late.isNotEmpty ? 'Running Late · New Time $late' : (mins > 0 ? 'Arriving In $mins Min' : 'Your Ride Is Arriving');
    final lines = st == 'started' ? ['Drop-Off: ${t['to_text'] ?? ''}', 'Pay the Agreed Fare in Cash on Arrival']
        : [st == 'arrived' ? 'Your Rider Is Waiting at the Pick-Up Location' : (t['driver_finishing'] == true || t['driver_finishing'] == 1) ? 'Your Rider Is Finishing a Trip Nearby' : 'Your Rider Is on the Way', 'Meet At: ${t['from_text'] ?? 'Pick-Up Location'}', 'Please Verify the Registration Number Before Boarding'];
    final code = '${t['start_code'] ?? ''}';
    final vline = [d['make'], d['colour']].where((x) => x != null && '$x'.isNotEmpty).join(' · ');
    final vehPh = (d['veh_photos'] as List?) ?? const [];
    final lm = t['last_msg'] is Map ? t['last_msg'] as Map : null;
    final unread = lm != null && lm['sender'] == 'driver' && _nn(lm['id']) > msgSeen;
    final top = MediaQuery.of(context).padding.top;
    final markers = <Marker>{
      if (_ll(t['from_lat'], t['from_lng']) != null) Marker(markerId: const MarkerId('p'), position: _ll(t['from_lat'], t['from_lng'])!, icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen)),
      if (st == 'started' && _ll(t['to_lat'], t['to_lng']) != null) Marker(markerId: const MarkerId('d'), position: _ll(t['to_lat'], t['to_lng'])!, icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed)),
      if (car != null) Marker(markerId: const MarkerId('car'), position: car!, icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure), zIndexInt: 3),
    };
    return Column(children: [
      Expanded(flex: 4, child: Stack(children: [
        if (noMap) Container(color: const Color(0xFFDCE3EA)) else GoogleMap(
          initialCameraPosition: CameraPosition(target: car ?? _ll(t['from_lat'], t['from_lng']) ?? const LatLng(34.0151, 71.5249), zoom: 14),
          onMapCreated: (c) { _map = c; _fit(true); },
          markers: markers,
          polylines: {if (_road.length > 1) Polyline(polylineId: const PolylineId('r'), points: _road, color: _ink, width: 5)},
          myLocationEnabled: false, myLocationButtonEnabled: false, zoomControlsEnabled: false, mapToolbarEnabled: false, compassEnabled: false, padding: EdgeInsets.only(top: top),
        ),
        if (widget.start['sos'] != false) Positioned(top: top + 10, right: 12, child: GestureDetector(
          // hold for 2 seconds, as on the web screen (a quick tap only explains)
          onTapDown: (_) { _sosT?.cancel(); _sosT = Timer(const Duration(seconds: 2), () { HapticFeedback.heavyImpact(); _leave('web', 'sos'); }); },
          onTapUp: (_) { if (_sosT?.isActive ?? false) { _sosT?.cancel(); _toast('Hold SOS for 2 Seconds to Alert the ZarRide Call Centre'); } },
          onTapCancel: () => _sosT?.cancel(),
          child: Container(width: 58, height: 58, decoration: const BoxDecoration(color: _red, shape: BoxShape.circle, boxShadow: [BoxShadow(blurRadius: 6, color: Color(0x33000000))]), alignment: Alignment.center,
            child: const Column(mainAxisSize: MainAxisSize.min, children: [Text('SOS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)), Text('HOLD', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w700))])))),
        Positioned(right: 12, bottom: 12, child: Material(color: Colors.white, shape: const CircleBorder(), elevation: 3, child: IconButton(tooltip: 'Map View: Rider, Me or Both', icon: const Icon(Icons.fullscreen), onPressed: _zoom))),
      ])),
      Expanded(flex: 6, child: SafeArea(top: false, child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16), children: [
        GestureDetector(onTap: () => setState(() => details = !details), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(head, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 2),
          _RotLine(lines),
        ])),
        const SizedBox(height: 10),
        Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(14)), child: Column(children: [
          Row(children: [
            GestureDetector(onTap: () => (d['has_photo'] == true || d['has_photo'] == 1) ? _leave('web', 'riderPhoto') : _toast('The Rider Photo Is Not Verified Yet'),
              child: CircleAvatar(radius: 24, backgroundColor: const Color(0xFFF2F4F7), backgroundImage: _photo != null ? MemoryImage(_photo!) : null, child: _photo == null ? Text(_initials(d['name']), style: const TextStyle(fontWeight: FontWeight.w700, color: _ink)) : null)),
            const SizedBox(width: 10),
            Expanded(child: GestureDetector(onTap: () => _leave('web', 'reviews'), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${d['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
              Row(children: [const Icon(Icons.star_rounded, size: 15, color: Color(0xFFF5A524)), Flexible(child: Text(' ${(_nn(d['rating']) == 0 ? 5 : _nn(d['rating'])).toStringAsFixed(1)} Rating', style: const TextStyle(color: _soft, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis))]),
              if (d['trips'] != null) Text('${_rs(d['trips']).substring(3)} Trips Completed', style: const TextStyle(color: _soft, fontSize: 12)),
            ]))),
            _round(Icons.chat_bubble_outline, 'Message', () => _leave('web', 'chat'), badge: unread),
            const SizedBox(width: 8),
            _round(Icons.call, 'Call Rider', () => '${d['phone'] ?? ''}'.isEmpty ? _toast('Number Not Available. Send a Message Instead.') : _open('tel:${d['phone']}'), green: true),
          ]),
          const Divider(height: 18),
          InkWell(onTap: () => vehPh.isEmpty ? _toast('Vehicle Photos Are Not Verified Yet') : _leave('web', 'vehPhotos'), child: Row(children: [
            const Icon(Icons.directions_car_filled_outlined, color: _ink),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(vline.isNotEmpty ? vline : '${d['vehicle_label'] ?? ''}', style: const TextStyle(fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(vehPh.isNotEmpty ? 'Tap to See Vehicle Photos' : 'Vehicle Details', style: const TextStyle(color: _soft, fontSize: 12)),
            ])),
            Container(padding: EdgeInsets.symmetric(horizontal: near ? 12 : 8, vertical: near ? 6 : 4), decoration: BoxDecoration(color: const Color(0xFFFFD84D), borderRadius: BorderRadius.circular(6), border: Border.all(color: _ink, width: 1.5)),
              child: Text('${d['plate'] ?? ''}'.isNotEmpty ? '${d['plate']}' : 'Registration Number Not Added', style: TextStyle(fontWeight: FontWeight.w900, fontSize: near ? 20 : 14, color: _ink, letterSpacing: 1))),
          ])),
          if (code.isNotEmpty && st != 'started') Container(margin: const EdgeInsets.only(top: 12), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF1E2328), borderRadius: BorderRadius.circular(12)), child: Column(children: [
            const Text('Start Code', style: TextStyle(color: Color(0xFFC9CED3), fontSize: 13)),
            const SizedBox(height: 6),
            Semantics(label: 'Start code ${code.split('').join(' ')}', child: Row(mainAxisAlignment: MainAxisAlignment.center, children: code.split('').map((n) => Container(width: 46, height: 54, margin: const EdgeInsets.symmetric(horizontal: 4), alignment: Alignment.center, decoration: BoxDecoration(color: const Color(0xFF2E353C), borderRadius: BorderRadius.circular(10)), child: Text(n, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900)))).toList())),
            const SizedBox(height: 6),
            Text(st == 'arrived' ? 'Tell This Code to the Rider When You Sit In' : 'The Trip Starts Only With This Code', style: const TextStyle(color: Color(0xFFC9CED3), fontSize: 13)),
          ])),
        ])),
        if ((st == 'accepted' || st == 'started') && _nn(d['loc_age']) > 120) _note2("Your Rider's Connection Is Weak · Last Updated ${(_nn(d['loc_age']) / 60).round().clamp(2, 999)} Min Ago", 'Your Rider Is Still on the Trip. The Location on the Map Updates as Soon as the Connection Is Back.', warn: true),
        if (live) Padding(padding: const EdgeInsets.only(top: 10), child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final q in _quick) ActionChip(label: Text(q), onPressed: () async { try { await api.call('POST', '/trips/${t['id']}/messages', {'body': q}); _toast('Message Sent: $q'); } catch (e) { _toast(e.toString()); } }),
          ActionChip(label: const Text('Flash My Screen', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)), backgroundColor: _red, side: BorderSide.none, onPressed: _flash),
        ])),
        if (t['women_ride'] == true || _nn(t['women_ride']) > 0) _note2('Women / Family Ride · Family-Verified Rider', null),
        if (t['mode'] == 'fixed' && st == 'accepted' && t['driver_finishing'] != true && _nn(t['fare']) <= _nn(t['offer'])) _note2('Your Rider Has Accepted at the Fair Price of ${_rs(t['fare'])}.', null, ok: true),
        if (t['mode'] == 'fixed' && st == 'accepted' && _nn(t['fare']) > _nn(t['offer'])) _note2(_nn(t['fare']) == _nn(t['far_offer']) ? 'A Rider From Further Away Accepted Your Offer of ${_rs(t['fare'])}.' : "You Accepted the Rider's Fare of ${_rs(t['fare'])}.", null, ok: true),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: _btn('Trip Details', () => setState(() => details = !details))),
          const SizedBox(width: 6),
          Expanded(child: _btn('Share Trip', () => _leave('web', 'share'))),
          const SizedBox(width: 6),
          Expanded(child: st != 'started' ? _btn(cancelArm ? 'Tap Again to Cancel' : 'Cancel Ride', busy ? null : _cancel, red: true) : _btn('Safety', () => _leave('web', 'safety'))),
        ]),
        if (details) ...[
          Container(margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFFF7F8FA), borderRadius: BorderRadius.circular(12)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Fare Breakdown', style: TextStyle(fontWeight: FontWeight.w800)),
            Text('${t['from_text'] ?? ''} → ${t['to_text'] ?? ''}', style: const TextStyle(color: _soft, fontSize: 13)),
            _kv('Distance', _nn(t['km']) > 0 ? '${_nn(t['km']).toStringAsFixed(1)} Km' : '—'),
            _kv('Your Offer', _rs(t['offer'])),
            _kv('Agreed Fare', _rs(t['fare'])),
            if (_nn(t['wait_charge']) > 0) _kv('Waiting Charge', _rs(t['wait_charge'])),
            if (_nn(t['res_due']) > 0) _kv('Previous Late Cancellation Fee', _rs(t['res_due'])),
            _kv('Payment Method', 'Cash'),
          ])),
          if ('${t['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Note: ${t['note']}', style: const TextStyle(fontSize: 13))),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: () => _leave('web', 'safety'), icon: const Icon(Icons.verified_user_outlined, size: 18), label: const Text('Safety Centre')),
          const Text('Free Cancellation for 2 Minutes After the Rider Accepts.', style: TextStyle(color: _soft, fontSize: 13)),
        ],
      ]))),
    ]);
  }

  Widget _btn(String l, VoidCallback? f, {bool red = false}) => OutlinedButton(
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12), foregroundColor: red ? _red : _ink, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: f, child: FittedBox(fit: BoxFit.scaleDown, child: Text(l, maxLines: 1, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))));
  Widget _round(IconData i, String label, VoidCallback f, {bool green = false, bool badge = false}) => Stack(children: [
        Material(color: green ? _good : const Color(0xFFF2F4F7), shape: const CircleBorder(), child: IconButton(tooltip: label, onPressed: f, icon: Icon(i, color: green ? Colors.white : _ink, size: 20))),
        if (badge) const Positioned(right: 4, top: 4, child: CircleAvatar(radius: 5, backgroundColor: _red)),
      ]);
  Widget _note2(String b, String? s, {bool warn = false, bool ok = false}) => Container(margin: const EdgeInsets.only(top: 10), width: double.infinity, padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: warn ? const Color(0xFFFFF4D6) : ok ? const Color(0xFFE7F6EE) : const Color(0xFFF7F8FA), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(b, style: TextStyle(fontSize: 13, fontWeight: warn ? FontWeight.w700 : FontWeight.w500, color: ok ? _good : _ink)), if (s != null) Text(s, style: const TextStyle(fontSize: 13))]));
  Widget _kv(String a, String b, {bool bold = false}) => Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [Expanded(child: Text(a, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w800 : FontWeight.w400))), Text(b, style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w800 : FontWeight.w600))]));

  // ---------- after the ride: pay, tip and rate (done in passenger.js)
  void _watchCash() {
    _cash?.cancel();
    _cash = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (cashOk) { _cash?.cancel(); return; }
      try { final r = await api.call('GET', '/trips/${t['id']}/cash-status') as Map; if (r['received'] == true && mounted) { setState(() { cashOk = true; tip = 0; other = false; }); _cash?.cancel(); } } catch (_) {}
    });
  }

  Widget _doneView() {
    final low = stars <= 2;
    final rating = Map<String, dynamic>.from((widget.start['rating'] ?? const {}) as Map);
    final good = ((rating['good'] as List?) ?? const ['Polite', 'Safe driving', 'Clean car', 'On time', 'Knew the way']).map((e) => '$e').toList();
    final bad = ((rating['bad'] as List?) ?? const ['Rude behaviour', 'Unsafe driving', 'Asked for more money', 'Late pick-up', 'Dirty car', 'Wrong route', 'Car / plate not same', 'Other']).map((e) => '$e').toList();
    final list = (low ? bad : good).where((g) => g != 'AC not working' || ['ride_ac', 'executive'].contains(t['vehicle'])).toList();
    final name = '${d['name'] ?? 'Your Rider'}'.split(' ').first;
    final inc = (_nn(t['fare']) - _nn(t['offer'])).clamp(0, 1e9);
    final tipNow = low ? 0 : (other ? (int.tryParse(_otherTip.text.replaceAll(RegExp(r'\D'), '')) ?? 0).clamp(0, 2000) : tip);
    final total = _nn(t['fare']) + _nn(t['res_due']) + tipNow;
    return SafeArea(child: Column(children: [Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), children: [
      if (cashOk) Container(padding: const EdgeInsets.all(10), margin: const EdgeInsets.only(bottom: 8), decoration: BoxDecoration(color: const Color(0xFFE7F6EE), borderRadius: BorderRadius.circular(10)), child: Text('$name Has Received Your Cash. Thank You!', textAlign: TextAlign.center, style: const TextStyle(color: _good, fontWeight: FontWeight.w700))),
      const Center(child: Text('You Have Arrived', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _ink))),
      Center(child: Text(cashOk ? 'Paid In Cash To ${d['name'] ?? 'Your Rider'}' : 'Please Pay ${d['name'] ?? 'Your Rider'} in Cash', style: const TextStyle(color: _soft))),
      Center(child: Padding(padding: const EdgeInsets.only(top: 4), child: Text(_rs(total), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: _ink)))),
      Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(12), decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(14)), child: Column(children: [
        Align(alignment: Alignment.centerLeft, child: Text('Trip ZR-${t['id']} · ${t['km'] ?? ''} km${t['ride_minutes'] != null ? ' · ${t['ride_minutes']} min' : ''}', style: const TextStyle(color: _soft, fontSize: 13))),
        if (t['mode'] == 'fixed') ...[_kv('Trip Fare', _rs(t['offer'])), if (inc > 0) _kv('Your Fare Increase', _rs(inc))] else _kv('Agreed Fare', _rs(t['fare'])),
        if (tipNow > 0) _kv('Tip for $name', _rs(tipNow)),
        if (_nn(t['res_due']) > 0) _kv('Previous Late Cancellation Fee', _rs(t['res_due'])),
        _kv('Total', _rs(total), bold: true),
        if (_nn(t['credit_used']) > 0) ...[_kv('Paid From Ride Credit', '− ${_rs(t['credit_used'])}'), _kv('Cash to the Rider', _rs(_nn(t['cash_due']) + tipNow), bold: true)],
        if (_nn(t['change_amt']) > 0) _note2('Change of ${_rs(t['change_amt'])} Is Now Your ZarRide Ride Credit. It Is Used on Your Next Ride.', null, ok: true),
      ])),
      const SizedBox(height: 12),
      Center(child: Text('How Was Your Ride With $name?', style: const TextStyle(fontWeight: FontWeight.w700))),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: List.generate(5, (i) => IconButton(iconSize: 38, tooltip: '${i + 1} stars', onPressed: () => setState(() { final was = stars <= 2; stars = i + 1; if ((stars <= 2) != was) tags.clear(); }), icon: Icon(i < stars ? Icons.star_rounded : Icons.star_outline_rounded, color: const Color(0xFFF5A524))))),
      if (low) const Padding(padding: EdgeInsets.only(bottom: 6), child: Text.rich(TextSpan(children: [TextSpan(text: 'What Went Wrong? ', style: TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: '(Choose at Least One)', style: TextStyle(color: _soft, fontSize: 13))]))),
      Wrap(alignment: low ? WrapAlignment.start : WrapAlignment.center, spacing: 8, runSpacing: 8, children: list.map((x) => FilterChip(label: Text(x), selected: tags.contains(x), selectedColor: low ? const Color(0xFFFDE2E2) : null, onSelected: (v) => setState(() => v ? tags.add(x) : tags.remove(x)))).toList()),
      const SizedBox(height: 10),
      if (low) ...[
        TextField(controller: _note, maxLines: 3, maxLength: 500, decoration: const InputDecoration(hintText: 'Tell Us More (What Happened?)', border: OutlineInputBorder())),
        CheckboxListTile(contentPadding: EdgeInsets.zero, value: complain, onChanged: (v) => setState(() => complain = v ?? false), controlAffinity: ListTileControlAffinity.leading, title: const Text('Send This as a Complaint to ZarRide. Our Team Replies Within 24 Hours.', style: TextStyle(fontSize: 14))),
      ] else ...[
        if (!cashOk) ...[
          const Text('Say Thank You With a Tip', style: TextStyle(fontWeight: FontWeight.w700)),
          Text('The Whole Tip Goes to $name. Pay It in Cash With the Fare.', style: const TextStyle(color: _soft, fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in [0, 20, 50, 100]) ChoiceChip(label: Text(a == 0 ? 'No Tip' : _rs(a)), selected: !other && tip == a, onSelected: (_) => setState(() { other = false; tip = a; })),
            ChoiceChip(label: const Text('Other'), selected: other, onSelected: (_) => setState(() { other = true; tip = 0; })),
          ]),
          if (other) Padding(padding: const EdgeInsets.only(top: 8), child: TextField(controller: _otherTip, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)], onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'Tip Amount in Rs (Up to 2,000)', border: OutlineInputBorder()))),
          const SizedBox(height: 10),
        ],
        TextField(controller: _note, maxLength: 300, decoration: const InputDecoration(hintText: 'Anything Else? (Optional)', border: OutlineInputBorder(), counterText: '')),
      ],
    ])),
      // Submit always on screen (pinned under the scrolling part)
      Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: FilledButton(style: FilledButton.styleFrom(backgroundColor: _red, minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        onPressed: busy ? null : _send,
        child: Text(low ? (complain ? 'Submit Rating and Complaint' : 'Submit Rating') : tipNow > 0 ? 'Submit · Tip ${_rs(tipNow)}' : 'Submit and Finish', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)))),
    ]));
  }

  Future<void> _send() async {
    final low = stars <= 2;
    if (low && tags.isEmpty) { _toast('Please Choose What Went Wrong'); return; }
    int tp = tip;
    if (!low && other) { final v = int.tryParse(_otherTip.text.replaceAll(RegExp(r'\D'), '')) ?? 0; if (v > 2000) { _toast('A Tip Can Be Up to Rs 2,000'); return; } tp = v; }
    if (low || cashOk) tp = 0;
    setState(() => busy = true);
    final name = '${d['name'] ?? 'your rider'}'.split(' ').first;
    try {
      final r = await api.call('POST', '/trips/${t['id']}/rate', {'stars': stars, 'tags': tags.toList(), 'note': _note.text.trim(), 'tip': tp, 'complain': low && complain ? 1 : 0}) as Map;
      if (r['complaint_id'] != null) { await _leave('complaint', r['complaint_id']); return; }
      await _leave('rated', tp > 0 ? 'Please Give ${_rs(tp)} Tip to $name With the Fare.' : 'Your Rating Helps Keep ZarRide Safe and Fair.');
    } catch (e) {
      if (e.toString() == 'Already rated') { await _leave('home'); return; }
      _toast(e.toString()); if (mounted) setState(() => busy = false);
    }
  }
}

/// The rotating status line under the heading (every 3.5 s, as on the web screen); only this line is redrawn.
class _RotLine extends StatefulWidget {
  const _RotLine(this.lines);
  final List<String> lines;
  @override
  State<_RotLine> createState() => _RotLineState();
}

class _RotLineState extends State<_RotLine> {
  int i = 0; Timer? _t;
  @override
  void initState() { super.initState(); _t = Timer.periodic(const Duration(milliseconds: 3500), (_) { if (mounted) setState(() => i++); }); }
  @override
  void dispose() { _t?.cancel(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final l = widget.lines[i % widget.lines.length];
    return AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: Text(l, key: ValueKey(l), style: const TextStyle(color: _soft, fontSize: 13), maxLines: 1, overflow: TextOverflow.ellipsis));
  }
}
