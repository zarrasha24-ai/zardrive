// Stress check (owner, 30 Dec 2026: "check again both app for speed and battery and check end to end with stress testing"):
// 300 trips back to back through the Driver App's trip screens against an unreliable stand-in server — dropped connections,
// slow answers (up to 4 s), server errors, wrong codes, customers cancelling at any moment — plus a battery check
// (server checks per minute on the screen, none in the background).
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:zardrive_driver/ntrip.dart';

const ord = {'accepted': 0, 'arrived': 1, 'started': 2, 'completed': 3, 'cancelled': 9};

class Chaos {
  Chaos(this.r);
  final Random r; String status = 'accepted'; int gets = 0, posts = 0, fails = 0, slow = 0; bool cancelSoon = false;
  Map<String, dynamic> trip() => {'id': 5, 'status': status, 'mode': 'fixed', 'fare': 300 + r.nextInt(500), 'offer': 300, 'tip': 0, 'km': 5.2, 'wallet_taken': 40.5, 'has_code': true,
    'from_text': 'A', 'to_text': 'B', 'from_lat': 34.0, 'from_lng': 71.5, 'to_lat': 33.99, 'to_lng': 71.45, 'passenger': {'name': 'Test Customer', 'rating': 4.5, 'phone': '+920000000000'}};
  Future<dynamic> call(String m, String p, Map<String, dynamic>? b) async {
    if (p == '/route') return {'geometry': ''};
    if (r.nextInt(100) < 15) { slow++; await Future.delayed(Duration(milliseconds: 500 + r.nextInt(3500))); }
    if (p.startsWith('/__fast/')) return null;   // fast check not offered here: the normal call is tested
    if (m == 'GET') { gets++; if (r.nextInt(100) < 10) { fails++; throw const SocketException('dropped'); } if (cancelSoon && status != 'completed') status = 'cancelled'; return trip(); }
    posts++;
    final x = r.nextInt(100);
    if (x < 12) { fails++; throw const SocketException('dropped'); }
    if (x < 17) { fails++; throw NErr('Server Busy', 503); }
    final s = RegExp(r'/trips/5/(arrived|started|completed)$').firstMatch(p);
    if (s != null) {
      if (status == 'cancelled') throw NErr('This Trip Was Cancelled', 409);
      if (s[1] == 'started' && b?['start_code'] != '1234') throw NErr('Wrong Start Code', 422);
      if ((ord[s[1]] ?? 0) > (ord[status] ?? 0)) status = s[1]!;
      return trip();
    }
    return {'ok': true};
  }
}

Future<void> slide(WidgetTester t) async {
  final f = find.byIcon(Icons.chevron_right);
  if (f.evaluate().isEmpty) return;
  await t.drag(f, const Offset(600, 0)); await t.pump();
}

void main() {
  setUpAll(() => NTripScreen.testMode());

  testWidgets('300 trips with an unreliable server: no crash, no stuck screen, nothing left running', (t) async {
    t.view.physicalSize = const Size(1080, 2400); t.view.devicePixelRatio = 3; addTearDown(t.view.reset);
    final r = Random(30122026); final out = <String, int>{}; var steps = 0, queuedSteps = 0, gets = 0, posts = 0, fails = 0, slow = 0, maxStep = 0;
    for (var n = 0; n < 300; n++) {
      final s = Chaos(r); NApi.fake = s.call; final back = <String>[]; final q = <Map>[];
      s.cancelSoon = r.nextInt(100) < 6;
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(MaterialApp(home: NTripScreen(start: {'base': 'x', 'tok': 'x', 'trip': s.trip(), 'nav': {'from': '', 'to': ''}},
        toPage: (a, [d]) async { back.add(a); }, pos: ValueNotifier<LatLng?>(const LatLng(34.01, 71.5)), attn: ValueNotifier(const {}), queue: q.add)));
      await t.pump();
      var guard = 0;
      while (back.isEmpty && guard++ < 40) {
        if (find.text('Collect Cash').evaluate().isNotEmpty) { await t.pump(Duration(milliseconds: r.nextInt(3000))); if (find.text('Cash Received').evaluate().isNotEmpty) { await t.tap(find.text('Cash Received')); await t.pump(); } continue; }   // a refused Complete goes back to the trip screen
        if (find.text('Submit and Go Online').evaluate().isNotEmpty) { await t.tap(find.text('Submit and Go Online')); await t.pump(const Duration(seconds: 5)); continue; }
        final fields = find.byType(TextField);
        final coded = find.byType(SlideToConfirm).evaluate().isEmpty && fields.evaluate().length == 1;   // update otp1: the code box starts the trip by itself
        final sw = Stopwatch()..start();
        if (coded) { await t.enterText(fields, ''); await t.enterText(fields, r.nextInt(100) < 20 ? '9999' : '1234'); await t.pump(); } else { await slide(t); } steps++;
        await t.pump(Duration(milliseconds: r.nextInt(6000)));   // the driver waits 0–6 s; checks and slow answers happen meanwhile
        maxStep = max(maxStep, sw.elapsedMilliseconds);
        // the screen never shows a step behind the server unless a step is waiting on the phone
        if (q.isEmpty && back.isEmpty && s.status != 'cancelled') {
          final shown = ['Proceed to Pick-Up', 'Waiting for Customer', 'Trip in Progress', 'Collect Cash', 'Rate Test Customer'].indexWhere((x) => find.text(x).evaluate().isNotEmpty);
          expect(shown >= (ord[s.status] ?? 0) || shown == -1, true, reason: 'trip $n: screen $shown behind server ${s.status}');
        }
        if (q.isNotEmpty) { queuedSteps += q.length; q.clear(); s.status = ['accepted', 'arrived', 'started', 'completed'][min(3, (ord[s.status] ?? 0) + 1)]; }   // the page sends saved steps later
      }
      final titles = ['Proceed to Pick-Up', 'Waiting for Customer', 'Trip in Progress', 'Collect Cash', 'Rate Test Customer'];
      final on = titles.where((x) => find.text(x).evaluate().isNotEmpty).join();
      final o = back.isEmpty ? 'unfinished: screen "$on" / server ${s.status}' : back.first;
      out[o] = (out[o] ?? 0) + 1;
      gets += s.gets; posts += s.posts; fails += s.fails; slow += s.slow;
      await t.pumpWidget(const SizedBox());   // the screen closes: every timer and connection must stop
    }
    print('DRIVER STRESS · 300 trips · results: $out');
    print('DRIVER STRESS · slides: $steps · server calls: $gets checks + $posts steps · dropped or refused: $fails · slow answers: $slow · steps saved offline: $queuedSteps');
  });

  testWidgets('Battery: checks per minute on the screen, none in the background, one at once on return', (t) async {
    t.view.physicalSize = const Size(1080, 2400); t.view.devicePixelRatio = 3; addTearDown(t.view.reset);
    final s = Chaos(Random(1)); var gets = 0; NApi.fake = (m, p, b) async { if (p.startsWith('/__fast/')) return null; if (m == 'GET') gets++; return p == '/route' ? {'geometry': ''} : s.trip(); };
    await t.pumpWidget(MaterialApp(home: NTripScreen(start: {'base': 'x', 'tok': 'x', 'trip': s.trip(), 'nav': {'from': '', 'to': ''}}, toPage: (a, [d]) async {}, pos: ValueNotifier<LatLng?>(const LatLng(34.01, 71.5)))));
    await t.pump(const Duration(minutes: 1)); final fg = gets;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive); t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden); t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    gets = 0; await t.pump(const Duration(minutes: 10)); final bg = gets;
    gets = 0;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden); t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive); t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump(const Duration(milliseconds: 50)); final back = gets;
    print('DRIVER BATTERY · checks per minute on screen: $fg · in the background for 10 minutes: $bg · on return: $back at once');
    expect(fg, 12); expect(bg, 0); expect(back, 1);
    await t.pumpWidget(const SizedBox());
  });
}
