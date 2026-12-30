// update ctv1 A-to-Z check: a whole ride through the customer app's own ride screens against a stand-in server.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zardrive/ctrip.dart';

class Server {
  String status = 'accepted'; Map<String, dynamic>? msg; bool cash = false; final calls = <String>[];
  Map<String, dynamic> trip() => {'id': 88, 'status': status, 'mode': 'fixed', 'fare': 420, 'offer': 380, 'km': 6.4, 'pickup_min': 6, 'eta_min': 14, 'start_code': '4827', 'vehicle': 'mini',
    'from_text': 'University Town', 'to_text': 'Hayatabad', 'from_lat': 34.005, 'from_lng': 71.496, 'to_lat': 33.99, 'to_lng': 71.448, if (msg != null) 'last_msg': msg,
    'driver': {'name': 'Imran Ali', 'rating': 4.9, 'trips': 1284, 'phone': '+923000000000', 'make': 'Suzuki Alto', 'colour': 'White', 'plate': 'LEB-1234', 'lat': 34.012, 'lng': 71.505, 'loc_age': 10}};
  Future<dynamic> call(String m, String p, Map<String, dynamic>? b) async {
    calls.add('$m $p${b == null ? '' : ' $b'}');
    if (p == '/route') return {'geometry': ''};
    if (m == 'GET' && p == '/trips/88') return trip();
    if (p == '/trips/88/cash-status') return {'received': cash};
    if (p == '/trips/88/rate') return (b?['complain'] == 1) ? {'complaint_id': 9} : {'ok': true};
    if (p == '/trips/88/cancel') { status = 'cancelled'; return {'ok': true}; }
    return {'ok': true};
  }
}

void main() {
  setUpAll(() => CTripScreen.testMode());
  Future<(Server, List<String>)> open(WidgetTester t, {String status = 'accepted'}) async {
    t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3; addTearDown(t.view.reset);
    await t.pumpWidget(const SizedBox());   // each trip is a new screen, as in the app
    final s = Server()..status = status; CApi.fake = s.call; final back = <String>[];
    await t.pumpWidget(MaterialApp(home: CTripScreen(start: {'base': 'x', 'tok': 'x', 'trip': s.trip(), 'msg_seen': 0, 'done_ok': true}, toPage: (a, [d]) async { back.add('$a${d == null ? '' : ' $d'}'); })));
    await t.pump();
    return (s, back);
  }

  testWidgets('A to Z: on the way → arrived → trip → pay, tip and rate', (t) async {
    final (s, back) = await open(t);
    expect(find.text('Arriving In 6 Min'), findsOneWidget); expect(find.text('LEB-1234'), findsOneWidget); expect(find.text('4'), findsOneWidget);
    expect(find.text('The Trip Starts Only With This Code'), findsOneWidget);
    await t.scrollUntilVisible(find.text("I'm at the Gate"), 120, scrollable: find.byType(Scrollable).first); await t.tap(find.text("I'm at the Gate")); await t.pump();
    expect(s.calls.any((c) => c.startsWith('POST /trips/88/messages') && c.contains("I'm at the Gate")), true);
    await t.drag(find.byType(ListView), const Offset(0, 1500)); await t.pump();   // back to the top
    s.status = 'arrived'; await t.pump(const Duration(seconds: 5));
    expect(find.text('Your Rider Has Arrived'), findsOneWidget); expect(find.text('Tell This Code to the Rider When You Sit In'), findsOneWidget);
    s.status = 'started'; await t.pump(const Duration(seconds: 5));
    expect(find.text('Arriving In 14 Min'), findsOneWidget); expect(find.text('Safety'), findsOneWidget); expect(find.text('Cancel Ride'), findsNothing);
    s.status = 'completed'; await t.pump(const Duration(seconds: 5));
    expect(find.text('You Have Arrived'), findsOneWidget); expect(find.text('Rs 420'), findsWidgets);
    await t.scrollUntilVisible(find.text('Rs 50'), 120, scrollable: find.byType(Scrollable).first); await t.tap(find.text('Rs 50')); await t.pump();
    expect(find.text('Rs 470'), findsWidgets); expect(find.text('Submit · Tip Rs 50'), findsOneWidget);
    await t.tap(find.text('Submit · Tip Rs 50')); await t.pump(); await t.pump();
    expect(s.calls.any((c) => c.startsWith('POST /trips/88/rate') && c.contains('stars: 5') && c.contains('tip: 50')), true);
    expect(back.last, contains('rated Please Give Rs 50 Tip to Imran'));
    print('CUSTOMER A-Z OK · server calls: ${s.calls.where((c) => !c.startsWith('POST /route')).join(' | ')}');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Low rating needs a reason and sends a complaint; tip goes when cash is received', (t) async {
    final (s, back) = await open(t, status: 'completed');
    s.cash = true; await t.pump(const Duration(seconds: 6));
    expect(find.text('Imran Has Received Your Cash. Thank You!'), findsOneWidget); expect(find.text('Say Thank You With a Tip'), findsNothing);
    await t.tap(find.byTooltip('1 stars')); await t.pump();
    await t.tap(find.text('Submit Rating and Complaint')); await t.pump();
    expect(find.text('Please Choose What Went Wrong'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Rude behaviour'), -120, scrollable: find.byType(Scrollable).first); await t.tap(find.text('Rude behaviour')); await t.pump();
    await t.tap(find.text('Submit Rating and Complaint')); await t.pump(); await t.pump();
    expect(s.calls.any((c) => c.startsWith('POST /trips/88/rate') && c.contains('complain: 1') && c.contains('tip: 0')), true);
    expect(back.last, 'complaint 9');
    print('CUSTOMER COMPLAINT OK');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('SOS needs a 2-second hold; cancel needs two taps; a rider message opens the chat', (t) async {
    final (s, back) = await open(t);
    await t.tap(find.text('SOS')); await t.pump();
    expect(back, isEmpty); expect(find.text('Hold SOS for 2 Seconds to Alert the ZarRide Call Centre'), findsOneWidget);
    final g = await t.startGesture(t.getCenter(find.text('SOS'))); await t.pump(const Duration(milliseconds: 2100)); await g.up(); await t.pump();
    expect(back.last, 'web sos');
    final (s2, back2) = await open(t);
    await t.scrollUntilVisible(find.text('Cancel Ride'), 120, scrollable: find.byType(Scrollable).first); await t.tap(find.text('Cancel Ride')); await t.pump();
    expect(s2.calls.any((c) => c.contains('/cancel')), false); expect(find.text('Tap Again to Cancel'), findsOneWidget);
    await t.tap(find.text('Tap Again to Cancel')); await t.pump(); await t.pump();
    expect(s2.calls.any((c) => c.startsWith('POST /trips/88/cancel')), true); expect(back2.last, 'home');
    final (s3, back3) = await open(t);
    s3.msg = {'id': 5, 'sender': 'driver'}; await t.pump(const Duration(seconds: 5));
    expect(back3.last, 'web chat');
    final (s4, back4) = await open(t);
    s4.status = 'searching'; await t.pump(const Duration(seconds: 5));
    expect(back4.last, startsWith('searching'));
    print('CUSTOMER HAND-OVERS OK');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('Fast check: the rider moves on the map without loading the full trip', (t) async {
    t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3; addTearDown(t.view.reset);
    await t.pumpWidget(const SizedBox());
    final s = Server(); var full = 0, fast = 0; double lat = 34.012;
    CApi.fake = (m, p, b) async { if (p.startsWith('/__fast/')) { fast++; lat += 0.001; return {'v': 'fp-${s.status}', 'status': s.status, 'driver': {'lat': lat, 'lng': 71.505}}; } if (m == 'GET' && p == '/trips/88') full++; return s.call(m, p, b); };
    await t.pumpWidget(MaterialApp(home: CTripScreen(start: {'base': 'x', 'tok': 'x', 'fast': 'https://x/rides/tq.php', 'trip': s.trip(), 'msg_seen': 0, 'done_ok': true}, toPage: (a, [d]) async {})));
    await t.pump(const Duration(seconds: 28));
    expect(fast, 7); expect(full, 1);
    s.status = 'arrived'; await t.pump(const Duration(seconds: 4));
    expect(full, 2); expect(find.text('Your Rider Has Arrived'), findsOneWidget);
    print('CUSTOMER FAST CHECK OK · 32 s on the ride screen: $fast fast checks, $full full trip loads; the rider moved $fast times on the map');
    await t.pumpWidget(const SizedBox());
  });
}
