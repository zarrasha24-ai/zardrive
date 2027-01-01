// update ntv1 (owner, 30 Dec 2026: "Go native trip but use existing screens"): the driver's trip screens drawn by the phone itself
// instead of a web page — same look, same words and the same server calls as rides-driver/driver.js trip(), collect() and
// rateCustomer(). The web page stays open underneath: it keeps sending the location, and takes over for anything rare
// (Message, Safety, shared cars, venue rides, schedules), so nothing a rider can do today is lost.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'glide.dart' show Road;
import 'gmap.dart';
import 'tripcam.dart';

const _red = Color(0xFFCC021B), _good = Color(0xFF1F7A4D), _ink = Color(0xFF101828), _soft = Color(0xFF667085), _line = Color(0xFFE3E6E9);
const _quick = ['I Have Arrived', 'Running 2 Min Late', 'Please Come to the Main Road'];   // DQ2 in driver.js
const _cancelWhy = ['Customer Asked Me To Cancel', 'Customer Not Answering The Phone', 'Customer Did Not Come', 'Vehicle Problem', 'Pick-Up Is Too Far', 'Other Reason'];

/// Talks to the same rider API as the web page, with the page's own sign-in token.
class NApi {
  NApi(this.base, this.tok, [this.perf]);
  final String base, tok;
  final void Function(String k, int ms, String x)? perf;   // speed meter: timings only
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 12)..idleTimeout = const Duration(seconds: 60);   // one kept-open connection: no new handshake per call
  static Future<dynamic> Function(String m, String path, Map<String, dynamic>? body)? fake;   // tests only: a stand-in server
  Future<dynamic> call(String m, String path, [Map<String, dynamic>? body]) async {
    if (fake != null) return fake!(m, path, body);
    final sw = Stopwatch()..start(); int code = 0;
    try { return await _call(m, path, body, (c) => code = c); } finally { perf?.call('api', sw.elapsedMilliseconds, '$m ${path.replaceAll(RegExp(r'\d+'), '#')} ${code == 0 ? 'fail' : code}'); }
  }
  Future<dynamic> _call(String m, String path, Map<String, dynamic>? body, void Function(int) st) async {
    final rq = await _http.openUrl(m, Uri.parse(base + path));
    rq.headers.set('Accept', 'application/json');
    rq.headers.set('Authorization', 'Bearer $tok');
    if (body != null) { rq.headers.contentType = ContentType.json; rq.write(jsonEncode(body)); }
    final rs = await rq.close().timeout(const Duration(seconds: 20));
    st(rs.statusCode);
    final txt = await rs.transform(utf8.decoder).join();
    Map j; try { j = jsonDecode(txt) as Map; } catch (_) { throw NErr('Something went wrong', rs.statusCode); }
    if (j['ok'] != true) throw NErr((j['error'] ?? 'Something went wrong').toString(), rs.statusCode);
    return j['data'];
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

class NErr implements Exception { NErr(this.msg, this.status); final String msg; final int status; @override String toString() => msg; }

String rs(dynamic v) { final n = (num.tryParse('$v') ?? 0).round(); final s = n.abs().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ','); return '${n < 0 ? '-' : ''}Rs $s'; }
String rs2(dynamic v) { final n = num.tryParse('$v') ?? 0; return 'Rs ${n.toStringAsFixed(2)}'; }
num nn(dynamic v) => num.tryParse('${v ?? 0}') ?? 0;
String initials(String? n) { final p = (n ?? '').trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList(); return p.isEmpty ? '?' : (p.first[0] + (p.length > 1 ? p.last[0] : '')).toUpperCase(); }
List<LatLng> decodeLine(String s) {
  final out = <LatLng>[]; int i = 0, lat = 0, lng = 0;
  while (i < s.length) {
    for (var k = 0; k < 2; k++) { int b, sh = 0, r = 0; do { b = s.codeUnitAt(i++) - 63; r |= (b & 0x1f) << sh; sh += 5; } while (b >= 0x20 && i < s.length); final d = (r & 1) != 0 ? ~(r >> 1) : (r >> 1); if (k == 0) { lat += d; } else { lng += d; } }
    out.add(LatLng(lat / 1e5, lng / 1e5));
  }
  return out.where((p) => p.latitude > 20 && p.latitude < 40 && p.longitude > 55 && p.longitude < 80).toList();
}

/// Opened by the page with {cmd:'ntrip', base, tok, trip, nav:{from,to}}; [toPage] runs window.zrNTrip(...) in the page.
class NTripScreen extends StatefulWidget {
  static void testMode() => _NTripState.noMap = true;
  const NTripScreen({super.key, required this.start, required this.toPage, required this.pos, this.gps, this.perf, this.attn, this.queue});
  final ValueNotifier<Map<String, dynamic>>? attn;   // from the page: alert (food order / offer ringing), fake (fake location), close (safety check)
  final void Function(Map<String, dynamic> step)? queue;   // no internet: the page keeps the step and sends it when the connection is back
  final void Function(String k, int ms, String x)? perf;
  final Map<String, dynamic> start;
  final Future<void> Function(String act, [Object? data]) toPage;
  final ValueNotifier<LatLng?> pos;   // the page passes on every location it sends to the server
  final Stream<Map<Object?, Object?>>? gps;   // update ntm1: the phone's own GPS, once a second, straight to the map
  @override
  State<NTripScreen> createState() => _NTripState();
}

class _NTripState extends State<NTripScreen> with WidgetsBindingObserver {
  static bool noMap = false;   // screen pictures in tests: no Google map there
  late final NApi api = NApi(widget.start['base'] as String, widget.start['tok'] as String, widget.perf);
  final _opened = Stopwatch()..start();
  late Map<String, dynamic> t = Map<String, dynamic>.from(widget.start['trip'] as Map);
  String _fv = ''; int _fullAt = 0;   // update fst1: last fingerprint and when the full trip was last loaded
  Map<String, dynamic> get nav => Map<String, dynamic>.from((widget.start['nav'] ?? const {}) as Map);
  String stage = 'trip';   // trip → collect → rate
  bool busy = false, stepSaving = false, blockCust = false;
  int tries = 0;
  bool queued = false;   // a step is waiting on the phone for the internet
  static const _ord = {'accepted': 0, 'arrived': 1, 'started': 2, 'completed': 3};
  Timer? _poll;
  // update ntm1 (owner, 1 Jan 2027: "go smooth trip"): the same smooth map as turn-by-turn. The car runs along the road, the map follows it,
  // and a new place does not redraw this screen (before: a pin that jumped every 3 seconds on a map that stood still).
  late final GBridge _map = GBridge(null, () => context);
  final TripCam _cam = TripCam(_ms);
  StreamSubscription<Map<Object?, Object?>>? _gpsSub;
  LatLng? _live; int _liveAt = 0, _lookAt = 0;   // newest reading straight from the phone
  double _course = 0;
  Road? _way;   // the road line, measured
  static int _ms() => DateTime.now().millisecondsSinceEpoch;
  LatLng? get _here => _live != null && _ms() - _liveAt < 10000 ? _live : widget.pos.value ?? _live;
  List<LatLng> _road = const [];
  String _roadKey = '', _fitKey = '';
  // update otp1 (owner, 1 Jan 2027: "start code like OTP, no swipe"): one code box; the trip starts by itself after the 4th digit
  final _code = TextEditingController();
  final _codeF = FocusNode();
  String _codeMsg = ''; bool _codeBad = false, _codeRetry = false;
  bool get _needCode => t['status'] == 'arrived' && (t['has_code'] == true || t['has_code'] == 1);
  int stars = 5; final tags = <String>{};
  num lastTip = 0;

  @override
  void initState() {
    super.initState();
    lastTip = nn(t['tip']);
    if (t['status'] == 'completed') stage = 'collect';
    if (widget.start['stage'] == 'rate') stage = 'rate';   // screen pictures only
    widget.pos.addListener(_moved);
    _gpsSub = widget.gps?.listen(_gps);
    _draw();
    widget.attn?.addListener(_attn);
    api.fastUrl = '${widget.start['fast'] ?? ''}';
    WidgetsBinding.instance.addObserver(this);
    _startPoll();
    _routeSoon();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.perf?.call('open', widget.start['t0'] is num ? DateTime.now().millisecondsSinceEpoch - (widget.start['t0'] as num).toInt() : _opened.elapsedMilliseconds, '${t['status']}'));   // first picture on screen
  }

  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); _poll?.cancel(); _gpsSub?.cancel(); widget.pos.removeListener(_moved); widget.attn?.removeListener(_attn); api.close(); _code.dispose(); _codeF.dispose(); super.dispose(); }

  // battery: no server checks while the app is not on the screen (driver in Google Maps or phone in the pocket); ride alerts still
  // ring through the app's own notifications. Back on the screen: one check at once, then every 5 seconds again.
  void _startPoll() { _poll?.cancel(); _poll = Timer.periodic(const Duration(seconds: 5), (_) => _refresh()); }
  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    if (st == AppLifecycleState.resumed) { if (stage != 'rate') { _refresh(); _startPoll(); } }
    else if (st == AppLifecycleState.paused || st == AppLifecycleState.hidden) { _poll?.cancel(); }
  }

  void _attn() { final a = widget.attn?.value ?? const {}; if (a['close'] != null) { _leave('web', a['close']); return; } if (mounted) setState(() {}); }

  // a place from the page (every 3 seconds): only needed when the phone's own readings do not come
  void _moved() {
    if (!mounted) return;
    if (_ms() - _liveAt > 3500) { _draw(); _look(); }
    _routeSoon();
  }

  void _gps(Map<Object?, Object?> m) {
    final la = nn(m['lat']).toDouble(), lo = nn(m['lng']).toDouble();
    if (!mounted || la == 0 || lo == 0 || m['mock'] == true || nn(m['acc'] ?? 999) > 60) return;
    final first = _here == null;
    _live = LatLng(la, lo); _liveAt = _ms();
    final v = nn(m['spd']).toDouble(); _cam.speed(v);
    if (m['brg'] != null && v > 2) _course = nn(m['brg']).toDouble();
    if (first) { _draw(); _routeSoon(); }
    _map.gps.add(m);
    _look();
  }

  /** The stops, the road and the car. The map itself leaves out what did not change. */
  void _draw() {
    final f = _ll('from_lat', 'from_lng'), to = _ll('to_lat', 'to_lng'), me = _here;
    final veh = '${t['vehicle'] ?? ''}'.isNotEmpty ? '${t['vehicle']}' : '${t['category'] ?? t['service'] ?? ''}';
    _map.scene.value = {
      'pins': [
        if (f != null) {'lat': f.latitude, 'lng': f.longitude, 'kind': 'from'},
        if (to != null) {'lat': to.latitude, 'lng': to.longitude, 'kind': 'to'},
        if (me != null) {'lat': me.latitude, 'lng': me.longitude, 'kind': RegExp('bike|parcel', caseSensitive: false).hasMatch(veh) ? 'bike' : 'car'},
      ],
      'lines': [if (_road.length > 1) [for (final p in _road) [p.latitude, p.longitude]]],
    };
  }

  /** Once a second: the map follows the car; a new road when the driver took another way. */
  void _look() {
    final me = _here, now = _ms(), st = '${t['status']}';
    if (me == null || stage != 'trip' || now - _lookAt < 800) return;
    _lookAt = now;
    final goal = st == 'started' ? _ll('to_lat', 'to_lng') : _ll('from_lat', 'from_lng');
    final left = goal == null ? 9999.0 : _dist(me, goal);
    final l = _way;
    if (l != null && left > 150 && (st == 'started' || st == 'accepted') && _cam.lost(l.near(me.latitude, me.longitude).$2)) { _cam.routed(); _roadKey = ''; _routeSoon(); }
    if (!_cam.follow(st)) return;
    final (z, tilt) = _cam.look(left, st != 'started');
    _map.onMessage(jsonEncode({'cmd': 'camera', 'lat': me.latitude, 'lng': me.longitude, 'zoom': z, 'bearing': _course == 0 ? 0.01 : _course, 'tilt': tilt}));
  }

  // the trip from the server every 5 seconds (the web screen asked every 6); a step being saved is never overwritten
  Future<void> _refresh() async {
    if (stepSaving || busy || stage == 'rate') return;
    try {
      // update fst1: the fast check first; the full trip only when something changed (and at least every 60 s)
      final f = await api.fast(t['id']); final now = DateTime.now().millisecondsSinceEpoch;
      if (!mounted) return;
      if (f != null && f['v'] == _fv && now - _fullAt < 60000) {
        return;
      }
      final v = Map<String, dynamic>.from(await api.call('GET', '/trips/${t['id']}') as Map);
      _fv = f?['v']?.toString() ?? ''; _fullAt = now;
      if (!mounted) return;
      if (v['status'] == 'moved' || v['status'] == 'cancelled') { _poll?.cancel(); await widget.toPage(v['status'] == 'cancelled' ? 'cancelled' : 'moved', v); if (mounted) Navigator.of(context).pop(); return; }
      if (stage == 'collect' && nn(v['tip']) != lastTip) { lastTip = nn(v['tip']); HapticFeedback.mediumImpact(); _toast('The Customer Added a Tip of ${rs(lastTip)}'); }
      if (queued && (_ord[v['status']] ?? 0) < (_ord[t['status']] ?? 0)) return;   // the saved step is not on the server yet
      if (queued) queued = false;
      if (stage == 'trip' && v['status'] == 'completed') stage = 'collect';
      final st0 = t['status'];
      setState(() => t = v);
      if (st0 != v['status']) _draw();
      _routeSoon();
    } catch (_) { /* keep the screen; next check in 5 s */ }
  }

  bool get toPickup => t['status'] != 'started';
  LatLng? _ll(String a, String b) { final la = num.tryParse('${t[a] ?? ''}'), ln = num.tryParse('${t[b] ?? ''}'); return la == null || ln == null || la == 0 ? null : LatLng(la.toDouble(), ln.toDouble()); }

  // the road to the next stop, like the web screen: to the pick-up, then (arrived or started) pick-up → drop-off
  Future<void> _routeSoon() async {
    final from = _ll('from_lat', 'from_lng'), to = _ll('to_lat', 'to_lng'), me = _here;
    // update ntm1: once the road to the pick-up is drawn it stays until the driver has arrived
    final atPick = t['status'] == 'arrived' || (t['status'] == 'accepted' && _roadKey != '${t['id']}:accepted:' && _fitKey != '${t['id']}:accepted:' && me != null && from != null && _dist(me, from) < 150);
    final goal = t['status'] == 'started' || atPick ? to : from;
    final start = atPick ? from : me;
    if (goal == null || start == null) return;
    final k = '${t['id']}:${t['status']}:${atPick ? 'p' : ''}';
    if (k == _roadKey) return;
    _roadKey = k; _cam.routed();
    try {
      final r = await api.call('POST', '/route', {'from_lat': start.latitude, 'from_lng': start.longitude, 'to_lat': goal.latitude, 'to_lng': goal.longitude}) as Map;
      if (!mounted || _roadKey != k) return;
      _road = decodeLine('${r['geometry'] ?? ''}');
      _way = _road.length > 1 ? Road([for (final p in _road) (p.latitude, p.longitude)]) : null;
      _draw();
    } catch (_) { _roadKey = ''; }
    _fit(k);
  }

  double _dist(LatLng a, LatLng b) { const r = 6371000.0; final dl = (b.latitude - a.latitude) * 0.0174533, dn = (b.longitude - a.longitude) * 0.0174533; final x = dn * math.cos((a.latitude + b.latitude) / 2 * 0.0174533); return r * math.sqrt(dl * dl + x * x); }

  void _fit(String k) {
    if (_fitKey == k) return;
    _fitKey = k; _whole();
  }

  void _whole() {
    final f = _ll('from_lat', 'from_lng'), to = _ll('to_lat', 'to_lng'), me = _here;
    // the road to the next stop, whole (to the pick-up: without the far-away drop-off)
    final pts = <LatLng>[..._road, if (_road.isEmpty || t['status'] != 'started') if (f != null) f, if (_road.isEmpty || t['status'] != 'accepted') if (to != null) to, if (me != null) me];
    if (pts.isEmpty) return;
    _cam.newRoad();
    _map.onMessage(jsonEncode({'cmd': 'fit', 'points': [for (final p in pts) [p.latitude, p.longitude]]}));
  }

  void _zoom() {
    final me = _here, waiting = t['status'] == 'arrived', goal = toPickup && !waiting ? _ll('from_lat', 'from_lng') : _ll('to_lat', 'to_lng');
    final to = switch (_cam.press(waiting)) { 1 => me, 2 => goal, _ => null };
    if (to != null) { _map.onMessage(jsonEncode({'cmd': 'camera', 'lat': to.latitude, 'lng': to.longitude, 'zoom': 17})); _lookAt = _ms(); }
    else { _whole(); }
  }

  void _toast(String m) { if (!mounted) return; ScaffoldMessenger.of(context).removeCurrentSnackBar(); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating, margin: EdgeInsets.fromLTRB(16, 0, 16, stage == 'rate' ? 16 : 96))); }   // never over the slide button

  // ---- actions (same calls as driver.js)
  Future<void> _step(String to) async {
    final body = <String, dynamic>{};
    if (to == 'started' && (t['has_code'] == true || t['has_code'] == 1)) return _startWithCode();
    final was = Map<String, dynamic>.from(t);
    // shows at once (as trs2 does on the web screen); goes back if the server refuses
    setState(() { stepSaving = true; t = {...t, 'status': to}; if (to == 'completed') stage = 'collect'; });
    HapticFeedback.mediumImpact();
    final sw = Stopwatch()..start();
    try {
      final v = await api.call('POST', '/trips/${t['id']}/$to', body.isEmpty ? null : body);
      widget.perf?.call('step', sw.elapsedMilliseconds, to);
      if (v is Map && mounted) setState(() => t = Map<String, dynamic>.from(v));
      if (to == 'completed') { try { final full = await api.call('GET', '/trips/${t['id']}'); if (mounted) setState(() => t = Map<String, dynamic>.from(full as Map)); } catch (_) {} }
    } catch (e) {
      if (e is! NErr) {   // no answer from the server at all
        if (to != 'started' && widget.queue != null) { widget.queue!({'trip': was['id'], 'to': to, 'at': DateTime.now().millisecondsSinceEpoch}); queued = true; if (mounted) setState(() => t = {...t, 'zr_offline': 1}); _toast('No Internet Right Now. This Step Is Saved on Your Phone and Sent When the Connection Is Back.'); return; }
        if (to == 'started') { if (mounted) setState(() { t = was; stage = 'trip'; tries++; }); _toast("Starting This Trip Needs the Internet to Check the Customer's Code. Please Try Again in a Moment."); return; }
      }
      try { final now = Map<String, dynamic>.from(await api.call('GET', '/trips/${was['id']}') as Map); if (now['status'] == to) { if (mounted) setState(() => t = now); return; } } catch (_) {}
      if (mounted) setState(() { t = was; stage = 'trip'; tries++; });
      _toast(e.toString());
    } finally { if (mounted) setState(() => stepSaving = false); _routeSoon(); }
  }

  /** update otp1: runs as soon as the 4th digit is in. The next screen comes only when the server has accepted the code. */
  Future<void> _startWithCode() async {
    final sc = _code.text;
    if (stepSaving || !_needCode) return;
    if (sc.length < 4) { _codeF.requestFocus(); return; }
    setState(() { stepSaving = true; _codeBad = _codeRetry = false; _codeMsg = 'Checking the Code…'; });
    final id = t['id'], sw = Stopwatch()..start();
    void started(Map v) { HapticFeedback.mediumImpact(); _codeF.unfocus(); _code.clear(); setState(() { t = Map<String, dynamic>.from(v); _codeMsg = ''; }); }
    try {
      final v = await api.call('POST', '/trips/$id/started', {'start_code': sc});
      widget.perf?.call('step', sw.elapsedMilliseconds, 'started');
      if (mounted) started(v is Map ? v : {...t, 'status': 'started'});
    } catch (e) {
      // the answer can get lost although the trip has started: look once
      try { final now = await api.call('GET', '/trips/$id') as Map; if (now['status'] == 'started') { if (mounted) started(now); return; } } catch (_) {}
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      if (e is NErr && e.status >= 400 && e.status < 500) { _code.clear(); setState(() { _codeBad = true; _codeMsg = e.toString(); }); if (e.status == 429) { _codeF.unfocus(); } else { _codeF.requestFocus(); } }
      else { setState(() { _codeBad = _codeRetry = true; _codeMsg = 'No Answer From the Server. The Code Is Kept. Please Tap Try Again.'; }); }
    } finally { if (mounted) setState(() => stepSaving = false); _routeSoon(); }
  }

  Widget _codeBox() => Container(margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFF1E2328), borderRadius: BorderRadius.circular(14)), child: Column(children: [
        const Text("Ask the Customer for the 4-Digit Start Code", style: TextStyle(color: Color(0xFFC9CED3), fontSize: 13)),
        const SizedBox(height: 8),
        SizedBox(width: 272, height: 60, child: Stack(children: [
          ListenableBuilder(listenable: Listenable.merge([_code, _codeF]), builder: (_, __) => Row(children: List.generate(4, (i) {
            final v = _code.text, on = _codeF.hasFocus && i == v.length.clamp(0, 3);
            return Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 5), alignment: Alignment.center,
                decoration: BoxDecoration(color: const Color(0xFF2E353C), borderRadius: BorderRadius.circular(10), border: Border.all(width: 2, color: _codeBad ? const Color(0xFFFF8A80) : on ? Colors.white : const Color(0xFF2E353C))),
                child: Text(i < v.length ? v[i] : '', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white))));
          }))),
          // one real text field over the four boxes: a tap anywhere opens the number keys, fast typing and Back work, a copied code can be pasted
          Positioned.fill(child: TextField(
            controller: _code, focusNode: _codeF, keyboardType: TextInputType.number, textInputAction: TextInputAction.done, maxLength: 4, showCursor: false, autocorrect: false, enableSuggestions: false,
            scrollPadding: const EdgeInsets.fromLTRB(20, 40, 20, 70), style: const TextStyle(color: Colors.transparent, fontSize: 26), maxLines: null, expands: true,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, TextInputFormatter.withFunction((was, now) => stepSaving ? was : now)],
            decoration: const InputDecoration(counterText: '', border: InputBorder.none),
            onChanged: (v) { if (_codeMsg.isNotEmpty && !stepSaving) setState(() { _codeMsg = ''; _codeBad = _codeRetry = false; }); if (v.length == 4) _startWithCode(); },
            onSubmitted: (_) => _startWithCode(),
          )),
        ])),
        const SizedBox(height: 8),
        Semantics(liveRegion: true, child: Text(_codeMsg.isEmpty ? 'The Trip Starts Automatically After the 4th Digit' : _codeMsg, textAlign: TextAlign.center, style: TextStyle(color: _codeBad ? const Color(0xFFFF8A80) : const Color(0xFFC9CED3), fontSize: 13, fontWeight: _codeMsg.isEmpty ? FontWeight.w400 : FontWeight.w700))),
        if (_codeRetry) Padding(padding: const EdgeInsets.only(top: 8), child: FilledButton(style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: _ink), onPressed: stepSaving ? null : _startWithCode, child: const Text('Try Again', style: TextStyle(fontWeight: FontWeight.w700)))),
      ]));

  Future<void> _quickMsg(String q) async { try { await api.call('POST', '/trips/${t['id']}/messages', {'body': q}); _toast('Message Sent'); } catch (e) { _toast(e.toString()); } }

  Future<void> _cancel() async {
    final why = await showModalBottomSheet<String>(context: context, showDragHandle: true, isScrollControlled: true, builder: (c) => SafeArea(child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Why Are You Cancelling? A Cancel Counts Against Your Record.', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
      ..._cancelWhy.map((w) => ListTile(title: Text(w), onTap: () => Navigator.pop(c, w))),
      TextButton(onPressed: () => Navigator.pop(c), child: const Text('Keep The Trip')),
    ]))));
    if (why == null) return;
    setState(() => busy = true);
    try { await api.call('POST', '/trips/${t['id']}/cancel', {'reason': 'driver cancelled: $why'}); _toast('Trip Cancelled. The Customer Is Being Given Another Rider.'); await _leave('home'); }
    catch (e) { _toast(e.toString()); } finally { if (mounted) setState(() => busy = false); }
  }

  Future<void> _leave(String act, [Object? data]) async { _poll?.cancel(); await widget.toPage(act, data); if (mounted) Navigator.of(context).pop(); }
  Future<void> _open(String u) async { if (u.isEmpty) return; try { await launchUrl(Uri.parse(u), mode: LaunchMode.externalApplication); } catch (_) {} }

  // ---------- screens
  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) { if (!did && stage == 'rate') _leave('home'); },   // back on the trip keeps the trip (like the web screen)
        child: Scaffold(backgroundColor: Colors.white, body: stage == 'trip' ? _tripView() : stage == 'collect' ? _collectView() : _rateView()),
      );

  Widget _steps(int st) => Row(children: List.generate(4, (i) => Expanded(child: Container(height: 4, margin: const EdgeInsets.symmetric(horizontal: 2), decoration: BoxDecoration(color: i <= st ? _red : _line, borderRadius: BorderRadius.circular(2))))));

  Widget _tripView() {
    final st = const {'accepted': 0, 'arrived': 1, 'started': 2, 'completed': 3}[t['status']] ?? 0;
    final title = const {'accepted': 'Proceed to Pick-Up', 'arrived': 'Waiting for Customer', 'started': 'Trip in Progress'}[t['status']] ?? 'Trip';
    final btn = const {'accepted': ['arrived', 'Slide to Confirm Arrival'], 'arrived': ['started', 'Slide to Start Trip'], 'started': ['completed', 'Slide to Complete Trip']}[t['status']] ?? const ['completed', 'Slide to Complete Trip'];
    final p = Map<String, dynamic>.from((t['passenger'] ?? const {}) as Map);
    final callTo = '${(t['for_name'] != null && '${t['for_name']}'.isNotEmpty ? t['for_phone'] : p['phone']) ?? ''}';
    final navU = '${(toPickup ? nav['from'] : nav['to']) ?? ''}';
    final hasCode = _needCode;
    final top = MediaQuery.of(context).padding.top;
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _map.insets.value = EdgeInsets.only(top: top + 40); });   // the car a little below the middle: more road ahead
    return Column(children: [
      Expanded(flex: hasCode ? 3 : 4, child: Stack(children: [
        if (noMap) Container(color: const Color(0xFFDCE3EA)) else BaseMap(bridge: _map, start: CameraPosition(target: _here ?? _ll('from_lat', 'from_lng') ?? const LatLng(34.0151, 71.5249), zoom: 15)),
        Positioned(right: 12, bottom: 12, child: Material(color: Colors.white, shape: const CircleBorder(), elevation: 3, child: IconButton(tooltip: 'Zoom: me, next stop or whole trip', icon: const Icon(Icons.fullscreen), onPressed: _zoom))),
        Positioned(left: 10, right: 10, top: top + 8, child: Column(children: [
          if (widget.attn?.value['fake'] == 1) _banner('Fake Location Is On', 'Your phone is using a fake-location app, so your location is not shared and you will not get requests. Turn it off in Settings › Developer Options › Select Mock Location App › No App.'),
          if (widget.attn?.value['alert'] == 1) GestureDetector(onTap: () => _leave('web', 'alert'), child: _banner('New Alert for You', 'Tap Here to See It')),
          if (t['pick_flag'] is Map && (t['status'] == 'accepted' || t['status'] == 'arrived')) _banner('Pick-Up Not Confirmed', "The customer's phone gave only a rough location (about ${_acc(t['pick_flag'])}). Please call the customer to confirm the pick-up place."),
        ])),
      ])),
      Expanded(flex: 6, child: SafeArea(top: false, child: Column(children: [Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), children: [
        _steps(st),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _ink))),
          OutlinedButton.icon(onPressed: () => _leave('web', 'safety'), icon: const Icon(Icons.shield_outlined, size: 18), label: const Text('Safety')),
        ]),
        const SizedBox(height: 10),
        Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(14)), child: Column(children: [
          Row(children: [
            CircleAvatar(radius: 22, backgroundColor: const Color(0xFFF2F4F7), child: Text(initials(p['name']), style: const TextStyle(fontWeight: FontWeight.w700, color: _ink))),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Flexible(child: Text('${p['name'] ?? 'Customer'}', style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis)), if (p['rating'] != null) ...[const SizedBox(width: 6), const Icon(Icons.star_rounded, size: 16, color: Color(0xFFF5A524)), Text(' ${p['rating']}', style: const TextStyle(color: _soft))]]),
              Text(toPickup ? 'Pick-Up Location: ${t['from_text'] ?? ''}' : 'Drop-Off Location: ${t['to_text'] ?? ''}', style: const TextStyle(color: _soft, fontSize: 13), maxLines: 2, overflow: TextOverflow.ellipsis),
            ])),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            _act(Icons.call, 'Call', () => callTo.isEmpty ? _toast('Number Not Available. Please Send a Message Instead.') : _open('tel:$callTo'), green: true),
            _act(Icons.chat_bubble_outline, 'Message', () => _leave('web', 'chat')),
            if (navU.isNotEmpty) _act(Icons.navigation_outlined, 'Navigate', () { if (t['status'] == 'accepted') api.call('POST', '/trips/${t['id']}/navigating', {}).catchError((_) => null); _open(navU); }),
          ]),
        ])),
        if (nn(t['women_ride']) > 0 || nn(t['cash_note']) > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 6, runSpacing: 6, children: [
          if (nn(t['women_ride']) > 0) _tag('Women / Family Ride', const Color(0xFFF2F4F7), _ink),
          if (nn(t['cash_note']) > 0) _tag('Pays With ${rs(t['cash_note'])}${nn(t['change_wallet']) > 0 ? ' · Change to His Ride Credit' : ''}', const Color(0xFFFFF4D6), const Color(0xFF6B4E00)),
        ])),
        if (t['num_state'] != null && t['num_state'] != 'bulk' && '${p['phone'] ?? ''}'.isEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Customer Number Hidden${p['masked'] != null ? ' · ${p['masked']}' : ''}. ${t['num_state'] == 'pending' ? 'Waiting for the Customer to Allow It…' : t['num_state'] == 'declined' ? 'The Customer Chose Message Only.' : 'Please Send a Message Instead.'}', style: const TextStyle(color: _soft, fontSize: 13))),
        if ('${t['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Note: ${t['note']}', style: const TextStyle(fontSize: 13))),
        if (hasCode) _codeBox(),
        const SizedBox(height: 10),
        Row(children: [const Expanded(child: Text('Agreed Fare', style: TextStyle(color: _soft))), Text(rs(t['fare']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800))]),
        if (t['status'] != 'started') Padding(padding: const EdgeInsets.only(top: 10), child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < _quick.length; i++) if (!(t['status'] == 'arrived' && i == 1)) ActionChip(label: Text(_quick[i]), onPressed: () => _quickMsg(_quick[i])),
        ])),
        if (t['status'] != 'started') Center(child: TextButton(onPressed: busy ? null : _cancel, child: const Text('Cancel Trip', style: TextStyle(color: _red, fontWeight: FontWeight.w700)))),
      ])),
        if (!hasCode) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: SlideToConfirm(key: ValueKey('${t['id']}:${t['status']}:$tries'), label: btn[1], busy: stepSaving, onDone: () => _step(btn[0]))),
      ]))),
    ]);
  }

  String _acc(dynamic f) { final a = nn((f as Map)['acc']); return a >= 1000 ? '${(a / 100).round() / 10} km' : '${a.round()} m'; }
  Widget _banner(String b, String s) => Container(width: double.infinity, margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: const Color(0xFFB42318), borderRadius: BorderRadius.circular(14), boxShadow: const [BoxShadow(blurRadius: 12, color: Color(0x40000000))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(b, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)), Text(s, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600))]));

  Widget _tag(String l, Color bg, Color fg) => Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)), child: Text(l, style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w700)));

  Widget _act(IconData i, String l, VoidCallback f, {bool green = false}) => Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: OutlinedButton(
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 10), foregroundColor: green ? _good : _ink, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: f, child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(i, size: 22), const SizedBox(height: 2), Text(l, style: const TextStyle(fontSize: 12))]))));

  Widget _row(String a, String b, {Color? c, bool bold = false}) => Padding(padding: const EdgeInsets.only(top: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 3, child: Text(a, style: const TextStyle(color: _soft, fontSize: 13))), const SizedBox(width: 8), Flexible(flex: 2, child: Text(b, textAlign: TextAlign.right, style: TextStyle(fontSize: 13, color: c, fontWeight: bold ? FontWeight.w800 : FontWeight.w600)))]));

  Widget _collectView() {
    final p = Map<String, dynamic>.from((t['passenger'] ?? const {}) as Map);
    final tip = nn(t['tip']), taken = nn(t['wallet_taken']), resDue = nn(t['res_due']);
    final total = nn(t['fare']) + tip + nn(t['booking_charge']) + resDue;
    final raised = t['mode'] == 'fixed' && nn(t['fare']) > nn(t['offer']);
    return SafeArea(child: Column(children: [Expanded(child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), children: [
      _steps(3),
      const SizedBox(height: 12),
      const Text('Collect Cash', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: _ink)),
      if (t['zr_offline'] == 1) Container(margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(10)), child: const Text('No Internet Right Now. The Trip Is Finished on Your Phone. The ZarRide Fee Is Worked Out and Shown in Your Wallet When the Connection Is Back.', style: TextStyle(fontSize: 13))),
      const SizedBox(height: 12),
      Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(border: Border.all(color: _line), borderRadius: BorderRadius.circular(14)), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Collect From ${p['name'] ?? 'the Customer'}', style: const TextStyle(color: _soft)),
        Text(rs(total), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: _ink)),
        if (raised) ...[_row('Trip Fare', rs(t['offer'])), _row('Agreed Increase', rs(nn(t['fare']) - nn(t['offer'])))],
        if (tip > 0) _row('${raised ? '' : 'Fare ${rs(t['fare'])} + '}Tip From the Customer (All Yours, No Fee)', '+ ${rs(tip)}', c: _good, bold: true)
        else const Padding(padding: EdgeInsets.only(top: 6), child: Text('If the Customer Adds a Tip, It Shows Here.', style: TextStyle(color: _soft, fontSize: 13))),
        if (nn(t['booking_charge']) > 0) _row('Venue Booking Charge (Included Above; Taken From Your Wallet for ZarRide)', rs(t['booking_charge'])),
        if (t['service'] == 'food') const Padding(padding: EdgeInsets.only(top: 6), child: Text('Plus the Food Bill You Paid at the Restaurant.', style: TextStyle(fontSize: 13))),
        if (resDue > 0) _row("Customer's Earlier Late Cancellation Fee (Included Above; Taken From Your Wallet for ZarRide)", rs(resDue)),
        if (nn(t['credit_used']) > 0) ...[_row("Paid From the Customer's Ride Credit (ZarRide Adds It to Your Wallet)", '− ${rs(t['credit_used'])}', bold: true), _row('Cash to Collect', rs(nn(t['cash_due']) + tip), c: _ink, bold: true)],
        if (nn(t['change_amt']) > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Customer Gave ${rs(t['cash_note'])}: Keep the Note. The Change of ${rs(t['change_amt'])} Is His Ride Credit and Was Taken From Your Wallet.', style: const TextStyle(color: _good, fontSize: 13))),
        const Divider(height: 20),
        _row('ZarRide Fee and Tax From Your Wallet', t['zr_offline'] == 1 ? 'Worked Out When Online' : '− ${rs2(taken)}', bold: true),
        if (t['zr_offline'] != 1) _row('You Keep', rs2(total - taken - resDue), c: _good, bold: true),
      ])),
      const SizedBox(height: 8),
      Text('Trip ZR-${t['id']} · ${t['km'] ?? ''} km. The Fee Is Listed in Wallet History.', style: const TextStyle(color: _soft, fontSize: 13)),
    ])),
      Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 12), child: FilledButton(style: FilledButton.styleFrom(backgroundColor: _good, minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        onPressed: () { api.call('POST', '/trips/${t['id']}/cash-received', {}).catchError((_) => null); setState(() => stage = 'rate'); },
        child: const Text('Cash Received', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)))),
    ]));
  }

  Widget _rateView() {
    final p = Map<String, dynamic>.from((t['passenger'] ?? const {}) as Map);
    final tagList = ((widget.start['rate_tags'] as List?) ?? const ['Ready on time', 'Polite', 'Exact pick-up', 'Kept me waiting', 'Wrong pick-up', 'Rude']).map((e) => '$e').toList();
    return SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: [
      const SizedBox(height: 20),
      Center(child: CircleAvatar(radius: 32, backgroundColor: const Color(0xFFF2F4F7), child: Text(initials(p['name']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: _ink)))),
      const SizedBox(height: 10),
      Center(child: Text('Rate ${p['name'] ?? 'the Customer'}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
      Center(child: Text('Trip ZR-${t['id']}${nn(t['tip']) > 0 ? ' · Tip of ${rs(t['tip'])} Received' : ''}', style: const TextStyle(color: _soft, fontSize: 13))),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: List.generate(5, (i) => IconButton(iconSize: 40, tooltip: '${i + 1} stars', onPressed: () => setState(() => stars = i + 1), icon: Icon(i < stars ? Icons.star_rounded : Icons.star_outline_rounded, color: const Color(0xFFF5A524))))),
      Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: tagList.map((x) => FilterChip(label: Text(x), selected: tags.contains(x), onSelected: (v) => setState(() => v ? tags.add(x) : tags.remove(x)))).toList()),
      const SizedBox(height: 10),
      const Center(child: Text("Only ZarRide and Other Riders See a Customer's Average Rating.", style: TextStyle(color: _soft, fontSize: 13), textAlign: TextAlign.center)),
      if (widget.start['block'] is Map) Builder(builder: (_) { final b = Map<String, dynamic>.from(widget.start['block'] as Map); final n = nn(b['n']), mx = nn(b['max']);
        return n >= mx ? Padding(padding: const EdgeInsets.only(top: 8), child: Text('You Have Blocked $mx Customers · Unblock One In Menu › Blocked Customers To Block Another', textAlign: TextAlign.center, style: const TextStyle(color: _soft, fontSize: 13)))
          : CheckboxListTile(value: blockCust, onChanged: (v) => setState(() => blockCust = v ?? false), controlAffinity: ListTileControlAffinity.leading, title: Text('Do Not Send Me This Customer Again ($n Of $mx Used)', style: const TextStyle(fontSize: 14))); }),
      const SizedBox(height: 16),
      FilledButton(style: FilledButton.styleFrom(backgroundColor: _red, minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
        onPressed: busy ? null : () async { setState(() => busy = true); try { await api.call('POST', '/trips/${t['id']}/rate-customer', {'stars': stars, 'tags': tags.toList()}); } catch (_) { /* already rated or offline: carry on */ } if (blockCust) { try { await api.call('POST', '/trips/${t['id']}/block-customer', {'reason': 'After rating'}); } catch (e) { _toast(e.toString()); } } await _leave('rated', {'stars': stars, 'blocked': blockCust}); },
        child: const Text('Submit and Go Online', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
      TextButton(onPressed: () => _leave('home'), child: const Text('Skip')),
    ]));
  }
}

/// "Slide to Confirm", so a trip never starts or ends by an accidental tap (update 476 on the web screen).
class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({super.key, required this.label, required this.onDone, this.busy = false});
  final String label; final VoidCallback onDone; final bool busy;
  @override
  State<SlideToConfirm> createState() => _SlideState();
}

class _SlideState extends State<SlideToConfirm> {
  double x = 0; bool done = false;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, box) {
        const k = 56.0; final max = box.maxWidth - k - 8;
        return Semantics(button: true, label: widget.label, onTap: widget.onDone, child: Container(height: 64, decoration: BoxDecoration(color: _red, borderRadius: BorderRadius.circular(32)), child: Stack(alignment: Alignment.centerLeft, children: [
          Center(child: widget.busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)) : Text(widget.label, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800))),
          Positioned(left: 4 + x, child: GestureDetector(
            onHorizontalDragUpdate: (d) { if (!done && !widget.busy) setState(() => x = (x + d.delta.dx).clamp(0, max)); },
            onHorizontalDragEnd: (_) { if (x > max * .85 && !done) { setState(() { done = true; x = max; }); widget.onDone(); } else { setState(() => x = 0); } },
            child: Container(width: k, height: k, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: const Icon(Icons.chevron_right, size: 34, color: _red)),
          )),
        ])));
      });
}

