// update ntv1 A-to-Z check: a whole trip through the Driver App's own trip screens against a stand-in server.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:zardrive_driver/ntrip.dart';

class Server {
  String status = 'accepted'; bool offline = false; final calls = <String>[];
  Map<String, dynamic> trip() => {'id': 77, 'status': status, 'mode': 'fixed', 'fare': 420, 'offer': 380, 'tip': 0, 'km': 6.4, 'wallet_taken': status == 'completed' ? 52.5 : 0,
    'has_code': true, 'from_text': 'University Town', 'to_text': 'Hayatabad', 'from_lat': 34.005, 'from_lng': 71.496, 'to_lat': 33.99, 'to_lng': 71.448, 'passenger': {'name': 'Ahmad Khan', 'rating': 4.8, 'phone': '+923000000000'}};
  Future<dynamic> call(String m, String p, Map<String, dynamic>? b) async {
    calls.add('$m $p${b == null ? '' : ' $b'}');
    if (p == '/route') return {'geometry': ''};
    if (offline && m == 'POST') throw const SocketException('no internet');
    if (m == 'GET' && p == '/trips/77') return trip();
    final s = RegExp(r'^/trips/77/(arrived|started|completed)$').firstMatch(p);
    if (m == 'POST' && s != null) {
      if (s[1] == 'started' && b?['start_code'] != '4827') throw NErr('Wrong Start Code', 422);
      status = s[1]!; return trip();
    }
    if (p.startsWith('/trips/77/')) return {'ok': true};
    throw NErr('Not Found', 404);
  }
}

Future<void> slide(WidgetTester t) async {
  await t.drag(find.byIcon(Icons.chevron_right), const Offset(600, 0));
  await t.pump(); await t.pump(const Duration(milliseconds: 100)); await t.pump(const Duration(milliseconds: 100));
}

void main() {
  setUpAll(() => NTripScreen.testMode());
  Future<(Server, List<String>, ValueNotifier<Map<String, dynamic>>, List<Map>)> open(WidgetTester t, {String status = 'accepted'}) async {
    t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3; addTearDown(t.view.reset);
    await t.pumpWidget(const SizedBox());   // each trip is a new screen, as in the app
    final s = Server()..status = status; NApi.fake = s.call;
    final back = <String>[]; final attn = ValueNotifier<Map<String, dynamic>>(const {}); final q = <Map>[];
    await t.pumpWidget(MaterialApp(home: NTripScreen(start: {'base': 'x', 'tok': 'x', 'trip': s.trip(), 'nav': {'from': 'https://maps.google.com', 'to': 'https://maps.google.com'}, 'block': {'n': 0, 'max': 3}},
      toPage: (a, [d]) async { back.add('$a${d == null ? '' : ' $d'}'); }, pos: ValueNotifier<LatLng?>(const LatLng(34.01, 71.5)), attn: attn, queue: q.add)));
    await t.pump();
    return (s, back, attn, q);
  }

  testWidgets('A to Z: accept → arrived → wrong code → right code → complete → cash → rate', (t) async {
    final (s, back, _, _) = await open(t);
    expect(find.text('Proceed to Pick-Up'), findsOneWidget);
    expect(find.text('Slide to Confirm Arrival'), findsOneWidget);
    await slide(t);
    expect(s.status, 'arrived'); expect(find.text('Waiting for Customer'), findsOneWidget);
    expect(find.text('Ask the Customer for the 4-Digit Start Code'), findsOneWidget);
    // no code → asks for it, nothing sent
    await slide(t);
    expect(s.calls.where((c) => c.startsWith('POST /trips/77/started')).length, 0);
    // wrong code → refused, screen stays, slide works again
    for (var i = 0; i < 4; i++) { await t.enterText(find.byType(TextField).at(i), '1'); }
    await slide(t);
    expect(find.text('Wrong Start Code'), findsOneWidget); expect(s.status, 'arrived'); expect(find.text('Slide to Start Trip'), findsOneWidget);
    // right code
    final code = '4827'; for (var i = 0; i < 4; i++) { await t.enterText(find.byType(TextField).at(i), code[i]); }
    await slide(t);
    expect(s.status, 'started'); expect(find.text('Trip in Progress'), findsOneWidget);
    expect(s.calls.any((c) => c.contains('start_code: 4827')), true);
    await slide(t);
    expect(s.status, 'completed'); expect(find.text('Collect Cash'), findsOneWidget);
    expect(find.text('Rs 420'), findsOneWidget); expect(find.text('Rs 367.50'), findsOneWidget);   // You Keep = 420 − 52.50
    await t.tap(find.text('Cash Received')); await t.pump();
    expect(s.calls.contains('POST /trips/77/cash-received {}'), true);
    expect(find.text('Rate Ahmad Khan'), findsOneWidget);
    await t.tap(find.byTooltip('4 stars')); await t.tap(find.text('Polite')); await t.tap(find.byType(Checkbox)); await t.pump();
    await t.tap(find.text('Submit and Go Online')); await t.pump(); await t.pump();
    expect(s.calls.any((c) => c.startsWith('POST /trips/77/rate-customer') && c.contains('stars: 4') && c.contains('Polite')), true);
    expect(s.calls.any((c) => c.startsWith('POST /trips/77/block-customer')), true);
    expect(back.last, startsWith('rated'));
    print('DRIVER A-Z OK · server calls: ${s.calls.where((c) => !c.startsWith('POST /route')).join(' | ')}');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('No internet: Arrived and Complete saved on the phone; Start Trip asks for the internet', (t) async {
    final (s, back, _, q) = await open(t);
    s.offline = true;
    await slide(t);
    expect(q.single['to'], 'arrived'); expect(find.text('Waiting for Customer'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));   // a check from the server (still "accepted") must not move the screen back
    expect(find.text('Waiting for Customer'), findsOneWidget);
    s.offline = false; s.status = 'arrived';
    for (var i = 0; i < 4; i++) { await t.enterText(find.byType(TextField).at(i), '4827'[i]); }
    s.offline = true; await slide(t);
    expect(find.textContaining('Starting This Trip Needs the Internet'), findsOneWidget); expect(find.text('Waiting for Customer'), findsOneWidget);
    s.offline = false; await slide(t); expect(s.status, 'started');
    s.offline = true; await slide(t);
    expect(q.last['to'], 'completed'); expect(find.text('Collect Cash'), findsOneWidget); expect(find.text('Worked Out When Online'), findsOneWidget);
    print('DRIVER OFFLINE OK · saved steps: $q');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Alerts, fake location, safety check, Message, cancel, customer cancelled', (t) async {
    final (s, back, attn, _) = await open(t);
    attn.value = {'fake': 1, 'alert': 1}; await t.pump();
    expect(find.text('Fake Location Is On'), findsOneWidget); expect(find.text('New Alert for You'), findsOneWidget);
    await t.tap(find.text('New Alert for You')); await t.pump();
    expect(back.last, 'web alert');
    final (s2, back2, attn2, _) = await open(t);
    attn2.value = {'close': 'check'}; await t.pump();
    expect(back2.last, 'web check');
    final (s3, back3, _, _) = await open(t);
    await t.tap(find.text('Message')); await t.pump(); expect(back3.last, 'web chat');
    final (s4, back4, _, _) = await open(t);
    await t.scrollUntilVisible(find.text('Cancel Trip'), 120); await t.tap(find.text('Cancel Trip')); await t.pumpAndSettle();
    await t.tap(find.text('Vehicle Problem')); await t.pump(); await t.pump();
    expect(s4.calls.any((c) => c.startsWith('POST /trips/77/cancel') && c.contains('driver cancelled: Vehicle Problem')), true); expect(back4.last, 'home');
    final (s5, back5, _, _) = await open(t);
    s5.status = 'cancelled'; await t.pump(const Duration(seconds: 6));
    expect(back5.last, startsWith('cancelled'));
    print('DRIVER HAND-OVERS OK');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Fast check: the full trip loads only when something changed (and every 60 s)', (t) async {
    t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3; addTearDown(t.view.reset);
    await t.pumpWidget(const SizedBox());
    final s = Server(); var full = 0, fast = 0;
    NApi.fake = (m, p, b) async { if (p.startsWith('/__fast/')) { fast++; return {'v': 'fp-${s.status}', 'status': s.status}; } if (m == 'GET' && p == '/trips/77') full++; return s.call(m, p, b); };
    await t.pumpWidget(MaterialApp(home: NTripScreen(start: {'base': 'x', 'tok': 'x', 'fast': 'https://x/rides/tq.php', 'trip': s.trip(), 'nav': {'from': '', 'to': ''}}, toPage: (a, [d]) async {}, pos: ValueNotifier<LatLng?>(const LatLng(34.01, 71.5)))));
    await t.pump(const Duration(seconds: 50));
    expect(fast, 10); expect(full, 1);   // the first check loads the trip; nothing changed after that
    s.status = 'cancelled'; await t.pump(const Duration(seconds: 5));
    expect(full, 2);   // the change is seen within one check
    print('DRIVER FAST CHECK OK · 55 s on the trip screen: $fast fast checks, $full full trip loads (was ${fast} full loads)');
    await t.pumpWidget(const SizedBox());
  });
}
