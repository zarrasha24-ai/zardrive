// update nrq1 (owner, 2 Jan 2027: "Go native request"): a ZarRide ride request drawn by the Driver App itself, full screen like Uber,
// with the same words and the same server calls as the web request card (rider/app.js ZRR) and rides-driver/driver.js request() /
// fixedRequest() / ownAmount(). The rider page stays underneath; it gets the answer back on window.zrNReq(act, data).
//   won  → the ride is his: the app opens its own Proceed to Pick-Up screen at once (no web page in between)
//   sent → his answer (customer's-offer ride, or a higher offer on a fixed fare) went to the customer
//   skip → skipped (or the time ran out); lost → another rider got it, or the request closed
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'gmap.dart';
import 'ntrip.dart' show NApi, NErr, rs, nn, decodeLine;

const _red = Color(0xFFCC021B), _ink = Color(0xFF101828), _soft = Color(0xFF667085), _line = Color(0xFFE3E6E9), _chip = Color(0xFFF2F4F7);
const _vn = {'bike': 'Bike Ride', 'mini': 'Zar Mini', 'ride_ac': 'AC Car', 'executive': 'Executive', 'rickshaw': 'Rickshaw', 'loader': 'Cargo', 'van': 'Van'};

class NReqResult { const NReqResult(this.act, [this.data]); final String act; final Object? data; }

/// Opened by the page with {cmd:'nreq', base, tok, req}. Pops with an [NReqResult].
class NReqScreen extends StatefulWidget {
  static void testMode() => _NReqState.noMap = true;
  const NReqScreen({super.key, required this.start, required this.pos, this.perf});
  final Map<String, dynamic> start;
  final ValueNotifier<LatLng?> pos;
  final void Function(String k, int ms, String x)? perf;
  @override
  State<NReqScreen> createState() => _NReqState();
}

class _NReqState extends State<NReqScreen> {
  static bool noMap = false;   // screen pictures in tests
  late final NApi api = NApi(widget.start['base'] as String, widget.start['tok'] as String, widget.perf);
  late final Map<String, dynamic> r = Map<String, dynamic>.from(widget.start['req'] as Map);
  late final GBridge _map = GBridge(null, () => context);
  final _ownC = TextEditingController();   // Your Amount box (kept until the screen closes)
  Timer? _tick, _wait;
  bool busy = false, done = false;
  num? sentPrice; int _sentAt = 0;
  String? _busyAct;

  bool get fixed => r['mode'] == 'fixed';
  num get fare => fixed ? nn(r['price']) : nn(r['offer']);
  num get short => nn(r['short']);
  /// fixed fare: 15 seconds from opening (as fixedRequest); a customer's offer: the "only for you" seconds, else 30 seconds on screen
  int get limit => fixed ? 15 : (nn(r['first_left']) > 0 ? nn(r['first_left']).toInt() : 30);
  int _secs = 0;   // seconds on screen, counted by the 1-second tick
  int get left => math.max(0, limit - _secs);

  @override
  void initState() {
    super.initState();
    HapticFeedback.heavyImpact();
    _draw();
    _road();
    widget.pos.addListener(_draw);
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _second());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fit();
      final t0 = widget.start['t0'];
      widget.perf?.call('req_open', t0 is num ? DateTime.now().millisecondsSinceEpoch - t0.toInt() : 0, fixed ? 'fixed' : 'offer');
    });
  }

  @override
  void dispose() { _tick?.cancel(); _wait?.cancel(); widget.pos.removeListener(_draw); api.close(); _ownC.dispose(); super.dispose(); }

  LatLng? _ll(String a, String b) { final la = nn(r[a]), lo = nn(r[b]); return la == 0 || lo == 0 ? null : LatLng(la.toDouble(), lo.toDouble()); }
  List<LatLng> _roadPts = const [];

  void _draw() {
    final f = _ll('from_lat', 'from_lng'), to = _ll('to_lat', 'to_lng'), me = widget.pos.value;
    final veh = '${r['vehicle'] ?? r['category'] ?? r['service'] ?? ''}';
    _map.scene.value = {
      'pins': [
        if (f != null) {'lat': f.latitude, 'lng': f.longitude, 'kind': 'from'},
        if (to != null) {'lat': to.latitude, 'lng': to.longitude, 'kind': 'to'},
        if (me != null) {'lat': me.latitude, 'lng': me.longitude, 'kind': RegExp('bike|parcel', caseSensitive: false).hasMatch(veh) ? 'bike' : 'car'},
      ],
      'lines': [
        if (_roadPts.length > 1) [for (final p in _roadPts) [p.latitude, p.longitude]]
        else if (f != null && to != null) [[f.latitude, f.longitude], [to.latitude, to.longitude]],
      ],
    };
  }

  /// the trip's road (pick-up → drop), same call as the app's trip screen
  Future<void> _road() async {
    final f = _ll('from_lat', 'from_lng'), to = _ll('to_lat', 'to_lng');
    if (f == null || to == null) return;
    try {
      final j = await api.call('POST', '/route', {'from_lat': f.latitude, 'from_lng': f.longitude, 'to_lat': to.latitude, 'to_lng': to.longitude}) as Map;
      if (!mounted) return;
      _roadPts = decodeLine('${j['geometry'] ?? ''}');
      _draw();
    } catch (_) { /* the straight line stays */ }
  }

  /// as driver.js: far from the pick-up → only the trip (his distance is in the "You →" chip); near → the trip and him
  void _fit() {
    final f = _ll('from_lat', 'from_lng'), to = _ll('to_lat', 'to_lng'), me = widget.pos.value;
    final pts = <LatLng>[if (f != null) f, if (to != null) to];
    if (me != null && f != null && math.sqrt(math.pow(me.latitude - f.latitude, 2) + math.pow((me.longitude - f.longitude) * 0.83, 2)) <= 0.018) pts.add(me);
    if (pts.isEmpty) return;
    _map.onMessage(jsonEncode({'cmd': 'fit', 'points': [for (final p in pts) [p.latitude, p.longitude]]}));
  }

  void _second() {
    if (!mounted || done) return;
    if (sentPrice != null) return;   // waiting for the customer: its own clock
    _secs++;
    if (left <= 0 && !busy) { _timeUp(); return; }
    setState(() {});
  }

  void _toast(String m) { if (!mounted) return; ScaffoldMessenger.of(context).removeCurrentSnackBar(); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating)); }

  void _close(NReqResult res) { if (done) return; done = true; _tick?.cancel(); _wait?.cancel(); if (mounted) Navigator.of(context).pop(res); }

  Future<void> _timeUp() async {
    if (fixed) { api.call('POST', '/trips/${r['id']}/skip').catchError((_) => null); }   // as fixedRequest: no answer = skipped
    _close(const NReqResult('skip', {'why': 'time'}));
  }

  /// the ride is his: the full trip for the app's own trip screen
  Future<void> _won() async {
    Object? trip;
    try { trip = await api.call('GET', '/trips/${r['id']}'); } catch (_) { trip = null; }
    _close(NReqResult('won', trip is Map ? trip : {'id': r['id']}));
  }

  Future<void> _take() async {
    if (busy) return;
    if (short > 0) { _toast('Top Up ${rs(short.ceil())} to Accept This Ride'); return; }
    setState(() { busy = true; _busyAct = 'take'; });
    try {
      if (fixed) {
        var res = Map<String, dynamic>.from(await api.call('POST', '/trips/${r['id']}/take', {'src': 'food'}) as Map);
        for (var i = 0; i < 15 && !['won', 'lost', 'none'].contains(res['state']); i++) {
          await Future.delayed(const Duration(seconds: 1));
          if (!mounted) return;
          res = Map<String, dynamic>.from(await api.call('GET', '/trips/${r['id']}/claim') as Map);
        }
        if (res['state'] == 'won') { await _won(); return; }
        _toast(res['reason'] == 'cancelled' ? 'The Customer Cancelled This Request.' : 'Another Rider Accepted This Ride First. You Are Still Online.');
        await Future.delayed(const Duration(milliseconds: 1200));
        _close(NReqResult('lost', {'reason': res['reason'] ?? res['state']}));
      } else {
        await _offer(fare);
      }
    } on NErr catch (e) { _toast(e.msg); if (mounted) setState(() { busy = false; _busyAct = null; }); }
    catch (_) { _toast('No Connection. Please Try Again.'); if (mounted) setState(() { busy = false; _busyAct = null; }); }
  }

  /// his answer to a customer's offer, or a higher price on a fixed fare (same call as the web screens)
  Future<void> _offer(num price, [String act = 'take']) async {
    setState(() { busy = true; _busyAct = act; });
    try {
      await api.call('POST', '/trips/${r['id']}/offers', {'price': price});
      if (!mounted) return;
      if (fixed) { _toast('Offer ${rs(price)} Sent. The Customer Decides.'); await Future.delayed(const Duration(milliseconds: 900)); _close(NReqResult('sent', {'price': price})); return; }
      setState(() { busy = false; _busyAct = null; sentPrice = price; _sentAt = DateTime.now().millisecondsSinceEpoch; });
      _wait = Timer.periodic(const Duration(seconds: 3), (_) => _check());
    } on NErr catch (e) { _toast(e.msg); if (mounted) setState(() { busy = false; _busyAct = null; }); }
    catch (_) { _toast('No Connection. Please Try Again.'); if (mounted) setState(() { busy = false; _busyAct = null; }); }
  }

  /// waiting for the customer (customer's-offer ride): his trip when the customer picks him, back to Home after 35 seconds
  bool _checking = false;
  Future<void> _check() async {
    if (_checking || done) return; _checking = true;
    try {
      final a = await api.call('GET', '/my/active') as Map?;
      final t = a?['trip'];
      if (t is Map && t['status'] == 'accepted' && '${t['id']}' == '${r['id']}') { _close(NReqResult('won', t)); return; }
      if (t is Map && t['status'] == 'accepted') { _close(NReqResult('won', t)); return; }
      if (DateTime.now().millisecondsSinceEpoch - _sentAt > 35000) { _close(NReqResult('sent', {'price': sentPrice})); return; }
      final q = await api.call('GET', '/driver/requests') as Map?;
      final open = ((q?['requests'] ?? const []) as List).any((x) => x is Map && '${x['id']}' == '${r['id']}');
      if (!open) { _toast('The Customer Chose Another Rider. You Are Still Online.'); await Future.delayed(const Duration(milliseconds: 1200)); _close(const NReqResult('lost', {'reason': 'chosen'})); }
    } catch (_) { /* try again in 3 seconds */ } finally { _checking = false; if (mounted) setState(() {}); }
  }

  Future<void> _skip() async {
    if (busy) return;
    if (fixed) { api.call('POST', '/trips/${r['id']}/skip').catchError((_) => null); }
    _close(const NReqResult('skip'));
  }

  /// three higher prices: a customer's offer +5 / 10 / 15 % (request()), a fixed fare +20 / 50 / 100 (roChips); never above the limit
  List<num> get ups {
    final out = <num>[];
    if (fixed) {
      if (r['can_offer'] != true && r['can_offer'] != 1) return out;
      final max = nn(r['offer_max']), base = nn(r['price']);
      for (final s in [20, 50, 100]) { final p = math.min(max, ((base + s) / 10).ceil() * 10); if (p > base && !out.contains(p)) out.add(p); }
    } else {
      final base = nn(r['offer']), top = nn(r['max_offer']) > 0 ? nn(r['max_offer']) : base * 1.5;
      for (final f in [1.05, 1.1, 1.15]) { final p = math.min(top, ((base * f * 100).round() / 500).ceil() * 5); if (p > base && !out.contains(p)) out.add(p); }
    }
    return out;
  }

  /// Your Amount (ownAmount in driver.js): between the customer's offer and the highest fare allowed
  Future<void> _own() async {
    final lo = nn(r['offer']), hi = nn(r['max_offer']) > 0 ? nn(r['max_offer']) : lo * 1.5;
    final c = _ownC..clear();
    final v = await showModalBottomSheet<num>(context: context, isScrollControlled: true, backgroundColor: Colors.white, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (cx) => StatefulBuilder(builder: (cx, set) {
        final n = num.tryParse(c.text) ?? 0, ok = n >= lo && n <= hi;
        final fee = nn(r['deduct']) > 0 && lo > 0 ? (nn(r['deduct']) * n / lo).round() : null;
        return Padding(padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(cx).viewInsets.bottom), child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Your Amount', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 4),
          Text('Customer Offered ${rs(lo)} · Up To ${rs(hi)}', style: const TextStyle(color: _soft)),
          const SizedBox(height: 12),
          TextField(controller: c, autofocus: true, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)], onChanged: (_) => set(() {}),
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800), decoration: InputDecoration(prefixText: 'Rs ', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)))),
          if (ok && fee != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('ZarRide Fee and Tax − ${rs(fee)} · You Keep ${rs(n - fee)}', style: const TextStyle(color: _soft))),
          const SizedBox(height: 12),
          SizedBox(height: 52, child: FilledButton(style: FilledButton.styleFrom(backgroundColor: _red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))), onPressed: ok ? () => Navigator.pop(cx, n) : null,
            child: Text(ok ? 'Send ${rs(n)} to the Customer' : 'Enter an Amount in the Range', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)))),
        ])));
      }));
    if (v != null && mounted && !done) await _offer(v, 'own');
  }

  String _km(dynamic v) { final n = nn(v); return n == 0 ? '' : n < 1 ? '${(n * 1000).round()} m' : '${n.toStringAsFixed(1)} km'; }
  String get _what { final c = '${r['category'] ?? r['service'] ?? ''}'; final w = c == 'parcel' ? 'Parcel' : c == 'bike' ? 'Bike Ride' : c == 'cargo' ? 'Cargo' : (_vn['${r['vehicle']}'] ?? (c == 'car' ? 'Car' : c)); return nn(r['sim']) == 1 ? '$w · Simulation' : w; }

  Widget _tag(String s, {Color bg = _chip, Color fg = _ink, IconData? ic}) => Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [if (ic != null) ...[Icon(ic, size: 14, color: const Color(0xFFE5A52E)), const SizedBox(width: 3)], Text(s, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg))]));

  Widget _stop(bool pick, String head, String text) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(padding: const EdgeInsets.only(top: 4), child: Container(width: 11, height: 11, decoration: BoxDecoration(color: pick ? _ink : _red, shape: pick ? BoxShape.circle : BoxShape.rectangle, borderRadius: pick ? null : BorderRadius.circular(2)))),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(head, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _ink)),
          Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, color: Color(0xFF475467))),
        ])),
      ]);

  Widget _ring() {
    final n = left;
    return SizedBox(width: 46, height: 46, child: Stack(alignment: Alignment.center, children: [
      SizedBox(width: 46, height: 46, child: CircularProgressIndicator(value: limit == 0 ? 0 : n / limit, strokeWidth: 4, backgroundColor: _line, color: n <= 5 ? _red : _ink)),
      Text('$n', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: _ink)),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final pm = nn(r['pickup_min']), tm = nn(r['trip_min']) > 0 ? nn(r['trip_min']) : math.max(3, (nn(r['km']) / 22 * 60).ceil());
    final st = nn(r['customer_stars'] ?? r['passenger_rating']), trips = nn(r['customer_trips'] ?? r['passenger_trips']);
    final keep = nn(r['deduct']) > 0 ? fare - nn(r['deduct']) : null;
    final carry = r['carry'] is Map ? Map<String, dynamic>.from(r['carry'] as Map) : null;
    final waiting = sentPrice != null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) { if (!did && !busy) _close(const NReqResult('close')); },   // back: the request stays on Home (not skipped)
      child: Scaffold(backgroundColor: Colors.white, body: Column(children: [
        Expanded(flex: 4, child: Stack(children: [
          if (noMap) Container(color: const Color(0xFFDCE3EA)) else BaseMap(bridge: _map, start: CameraPosition(target: _ll('from_lat', 'from_lng') ?? widget.pos.value ?? const LatLng(34.0151, 71.5249), zoom: 14)),
          Positioned(left: 12, right: 12, top: top + 10, child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            if (nn(r['pickup_km']) > 0) Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _tag('To Pick-Up ${pm > 0 ? '${pm.round()} Min · ' : ''}${_km(r['pickup_km'])}', bg: Colors.white))) else const SizedBox(),
            const SizedBox(width: 8),
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: _tag('Trip ${tm.round()} Min${nn(r['km']) > 0 ? ' · ${_km(r['km'])}' : ''}', bg: _red, fg: Colors.white))),
          ])),
        ])),
        SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Wrap(spacing: 6, runSpacing: 6, children: [
            _tag('ZarRide · $_what', bg: _red, fg: Colors.white),
            if (nn(r['first_left']) > 0) _tag('Only For You', bg: const Color(0xFFDCFAE6), fg: const Color(0xFF0B5C2E)),
            if (carry != null) ...[_tag(carry['after'] == true ? 'Next Job Queued' : carry['tone'] == 'grey' ? '${nn(carry['side_km']).toStringAsFixed(1)} km Off Route' : 'On Your Route', bg: carry['tone'] == 'grey' ? _chip : const Color(0xFFDCFAE6), fg: carry['tone'] == 'grey' ? const Color(0xFF344054) : const Color(0xFF0B5C2E))],
            ])),
            if (!waiting) ...[const SizedBox(width: 8), _ring()],
          ]),
          const SizedBox(height: 8),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(rs(fare), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: _ink, height: 1.05)))),
            const SizedBox(width: 8),
            Padding(padding: const EdgeInsets.only(bottom: 5), child: _tag(fixed ? 'Fixed Fare' : "Customer's Offer", fg: const Color(0xFF475467))),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            st > 0 ? _tag(st.toStringAsFixed(1), ic: Icons.star) : _tag('New Customer'),
            if (trips > 0) _tag('${trips.round()} Rides'),
            _tag('Cash'),
            if (keep != null) _tag('You Keep ${rs(keep)}', bg: const Color(0xFFDCFAE6), fg: const Color(0xFF0B5C2E)),
          ]),
          const SizedBox(height: 10),
          const Divider(height: 1, color: _line),
          const SizedBox(height: 10),
          _stop(true, 'Pick-Up${pm > 0 ? ' · ${pm.round()} Min' : ''}', '${r['from_text'] ?? ''}'),
          const SizedBox(height: 8),
          _stop(false, 'Drop · ${tm.round()} Min', '${r['to_text'] ?? ''}'),
          if ('${r['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Note: ${r['note']}', style: const TextStyle(fontSize: 13, color: Color(0xFF475467)))),
          const SizedBox(height: 12),
          if (waiting) ...[
            Container(padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: _chip, borderRadius: BorderRadius.circular(14)), child: Row(children: [
              const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 3, color: _red)),
              const SizedBox(width: 12),
              Expanded(child: Text('Offer ${rs(sentPrice)} Sent. Waiting for the Customer…', style: const TextStyle(fontWeight: FontWeight.w700, color: _ink))),
            ])),
            const SizedBox(height: 8),
            TextButton(onPressed: () => _close(NReqResult('sent', {'price': sentPrice})), child: const Text('Back to Home', style: TextStyle(color: _red, fontWeight: FontWeight.w700))),
          ] else ...[
            if (ups.isNotEmpty || !fixed) Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [
              for (final p in ups) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: OutlinedButton(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 10), foregroundColor: _ink, side: const BorderSide(color: Color(0xFFD0D5DD), width: 1.5), shape: const StadiumBorder()),
                onPressed: busy || short > 0 ? null : () => _offer(p, 'up$p'), child: _busyAct == 'up$p' ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : FittedBox(fit: BoxFit.scaleDown, child: Text(rs(p), style: const TextStyle(fontWeight: FontWeight.w700)))))),
              if (!fixed) Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: OutlinedButton(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 10), foregroundColor: _ink, side: const BorderSide(color: Color(0xFFD0D5DD), width: 1.5), shape: const StadiumBorder()),
                onPressed: busy || short > 0 ? null : _own, child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Your Amount', maxLines: 1, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)))))),
            ])),
            if (short > 0) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Top Up ${rs(short.ceil())} to Accept This Ride', textAlign: TextAlign.center, style: const TextStyle(color: _red, fontWeight: FontWeight.w700))),
            Row(children: [
              Expanded(child: SizedBox(height: 54, child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _red, disabledBackgroundColor: const Color(0xFFE8A3AB), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: busy || short > 0 ? null : _take,
                child: _busyAct == 'take' ? FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)), const SizedBox(width: 10), Text(fixed ? 'Confirming…' : 'Sending…', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white))]))
                  : FittedBox(fit: BoxFit.scaleDown, child: Text('Accept · ${rs(fare)}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)))))),
              const SizedBox(width: 8),
              SizedBox(width: 96, height: 54, child: OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: _ink, side: const BorderSide(color: Color(0xFFD0D5DD), width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                onPressed: busy ? null : _skip, child: const FittedBox(fit: BoxFit.scaleDown, child: Text('Skip', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))))),
            ]),
            if (fixed) const Padding(padding: EdgeInsets.only(top: 8), child: Text('First To Accept Gets It. No Answer Means Skipped.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: _soft))),
          ],
        ]))),
      ])),
    );
  }
}

/// Google Maps directions to a place (the trip screen's Navigate button)
String navTo(dynamic lat, dynamic lng) { final a = nn(lat), b = nn(lng); return a == 0 || b == 0 ? '' : 'https://www.google.com/maps/dir/?api=1&destination=$a,$b&travelmode=driving'; }
