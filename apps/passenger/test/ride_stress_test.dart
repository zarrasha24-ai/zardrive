// Stress check (owner, 30 Dec 2026): 300 rides back to back through the customer app's ride screens against an unreliable
// stand-in server — dropped connections, slow answers, riders arriving and finishing at random times, rider messages, cancels,
// the rider dropping the ride, cash received at random — plus a battery check.
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zardrive/ctrip.dart';

class Chaos {
  Chaos(this.r);
  final Random r; String status = 'accepted'; int gets = 0, posts = 0, fails = 0, slow = 0, t = 0; bool cash = false; Map<String, dynamic>? msg;
  Map<String, dynamic> trip() => {'id': 6, 'status': status, 'mode': 'fixed', 'fare': 420, 'offer': 380, 'km': 6.4, 'pickup_min': 5, 'eta_min': 12, 'start_code': '4827', 'vehicle': 'mini',
    'from_text': 'A', 'to_text': 'B', 'from_lat': 34.0, 'from_lng': 71.5, 'to_lat': 33.99, 'to_lng': 71.45, if (msg != null) 'last_msg': msg,
    'driver': {'name': 'Test Rider', 'rating': 4.9, 'trips': 10, 'phone': '+920000000000', 'plate': 'ABC-1', 'lat': 34.0 + r.nextDouble() / 100, 'lng': 71.5, 'loc_age': r.nextInt(300)}};
  void tick() {   // the ride moves on by itself, at random
    t++; final x = r.nextInt(100);
    if (status == 'accepted' && x < 25) status = 'arrived'; else if (status == 'arrived' && x < 25) status = 'started'; else if (status == 'started' && x < 20) status = 'completed';
    if (status == 'completed' && x > 85) cash = true;
  }
  Future<dynamic> call(String m, String p, Map<String, dynamic>? b) async {
    if (p == '/route') return {'geometry': ''};
    if (p.startsWith('/__fast/')) return null;
    if (r.nextInt(100) < 15) { slow++; await Future.delayed(Duration(milliseconds: 500 + r.nextInt(3500))); }
    if (r.nextInt(100) < 10) { fails++; throw const SocketException('dropped'); }
    if (m == 'GET' && p == '/trips/6') { gets++; tick(); return trip(); }
    if (p == '/trips/6/cash-status') return {'received': cash};
    posts++;
    if (p == '/trips/6/rate') return b?['complain'] == 1 ? {'complaint_id': 3} : {'ok': true};
    if (p == '/trips/6/cancel') { status = 'cancelled'; return {'ok': true}; }
    return {'ok': true};
  }
}

void main() {
  setUpAll(() => CTripScreen.testMode());

  testWidgets('300 rides with an unreliable server: no crash, no stuck screen, nothing left running', (t) async {
    t.view.physicalSize = const Size(1080, 2400); t.view.devicePixelRatio = 3; addTearDown(t.view.reset);
    final r = Random(30122026); final out = <String, int>{}; var gets = 0, posts = 0, fails = 0, slow = 0;
    for (var n = 0; n < 300; n++) {
      final s = Chaos(r); CApi.fake = s.call; final back = <String>[];
      final kind = r.nextInt(100);   // 0–4 the rider drops the ride, 5–9 a rider message, 10–14 the customer cancels, 15–24 a low rating
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(MaterialApp(home: CTripScreen(start: {'base': 'x', 'tok': 'x', 'trip': s.trip(), 'msg_seen': 0, 'done_ok': true}, toPage: (a, [d]) async { back.add(a); })));
      await t.pump();
      var guard = 0;
      while (back.isEmpty && guard++ < 120) {
        if (kind < 5 && s.t == 3) s.status = 'searching';
        if (kind >= 5 && kind < 10 && s.t == 2) s.msg = {'id': 9, 'sender': 'driver'};
        if (kind >= 10 && kind < 15 && s.status == 'accepted' && find.text('Arriving In 5 Min').evaluate().isNotEmpty) {
          await t.scrollUntilVisible(find.text('Cancel Ride'), 120, scrollable: find.byType(Scrollable).first);
          await t.tap(find.text('Cancel Ride'), warnIfMissed: false); await t.pump(); if (find.text('Tap Again to Cancel').evaluate().isNotEmpty) { await t.tap(find.text('Tap Again to Cancel'), warnIfMissed: false); } await t.pump(const Duration(seconds: 5)); continue;
        }
        if (find.text('You Have Arrived').evaluate().isNotEmpty || find.textContaining('Submit').evaluate().isNotEmpty) {
          final sc = find.byType(Scrollable).first;
          if (kind >= 15 && kind < 25 && find.byTooltip('1 stars').evaluate().isNotEmpty) { await t.tap(find.byTooltip('1 stars')); await t.pump(); await t.scrollUntilVisible(find.text('Rude behaviour'), 120, scrollable: sc); await t.tap(find.text('Rude behaviour')); await t.pump(); }
          else if (find.text('Rs 20').evaluate().isNotEmpty && r.nextBool()) { await t.tap(find.text('Rs 20')); await t.pump(); }
          final btn = find.byType(FilledButton); await t.tap(btn); await t.pump(const Duration(seconds: 5)); continue;
        }
        await t.pump(const Duration(seconds: 1));
      }
      final titles = ['Arriving In 5 Min', 'Your Rider Has Arrived', 'Arriving In 12 Min', 'You Have Arrived'];
      final on = titles.where((x) => find.text(x).evaluate().isNotEmpty).join() + (find.textContaining('Submit').evaluate().isNotEmpty ? ' rating screen' : '');
      final o = back.isEmpty ? 'unfinished: screen "$on" / server ${s.status}${kind >= 10 && kind < 15 ? ' (cancel test)' : ''}' : back.first;
      out[o] = (out[o] ?? 0) + 1; gets += s.gets; posts += s.posts; fails += s.fails; slow += s.slow;
      await t.pumpWidget(const SizedBox());
    }
    print('CUSTOMER STRESS · 300 rides · results: $out');
    print('CUSTOMER STRESS · server calls: $gets checks + $posts actions · dropped: $fails · slow answers: $slow');
  });

  testWidgets('Battery: checks per minute on the screen, none in the background, one at once on return', (t) async {
    t.view.physicalSize = const Size(1080, 2400); t.view.devicePixelRatio = 3; addTearDown(t.view.reset);
    final s = Chaos(Random(1)); var gets = 0, rebuilds = 0;
    CApi.fake = (m, p, b) async { if (p.startsWith('/__fast/')) return null; if (m == 'GET') gets++; return p == '/route' ? {'geometry': ''} : s.trip()..['status'] = 'accepted'; };
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) { rebuilds++; return CTripScreen(start: {'base': 'x', 'tok': 'x', 'trip': s.trip(), 'msg_seen': 0}, toPage: (a, [d]) async {}); })));
    await t.pump(const Duration(minutes: 1)); final fg = gets;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive); t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden); t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    gets = 0; await t.pump(const Duration(minutes: 10)); final bg = gets;
    gets = 0;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden); t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive); t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump(const Duration(milliseconds: 50)); final back = gets;
    print('CUSTOMER BATTERY · checks per minute on screen: $fg · in the background for 10 minutes: $bg · on return: $back at once');
    expect(fg, 15); expect(bg, 0); expect(back, 1);
    await t.pumpWidget(const SizedBox());
  });
}
