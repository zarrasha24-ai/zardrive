// update nrq1 A-to-Z check: the app's own ride request screen against a stand-in server.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:zardrive_driver/nreq.dart';
import 'package:zardrive_driver/ntrip.dart' show NApi, NErr;

class Server {
  String claim = 'won'; bool chosen = false; bool open = true; final calls = <String>[];
  Future<dynamic> call(String m, String p, Map<String, dynamic>? b) async {
    calls.add('$m $p${b == null ? '' : ' $b'}');
    if (p == '/route') return {'geometry': ''};
    if (m == 'POST' && p == '/trips/9/take') return {'state': 'wait'};
    if (m == 'GET' && p == '/trips/9/claim') return {'state': claim, 'reason': claim == 'lost' ? 'taken' : null};
    if (m == 'GET' && p == '/trips/9') return {'id': 9, 'status': 'accepted', 'from_lat': 34.0, 'from_lng': 71.5, 'to_lat': 33.99, 'to_lng': 71.45};
    if (m == 'POST' && p == '/trips/9/offers') { if ((b?['price'] ?? 0) > 600) throw NErr('Too High', 422); return {'ok': true}; }
    if (m == 'POST' && p == '/trips/9/skip') return {'ok': true};
    if (m == 'GET' && p == '/my/active') return {'trip': chosen ? {'id': 9, 'status': 'accepted'} : null};
    if (m == 'GET' && p == '/driver/requests') return {'requests': open ? [{'id': 9}] : []};
    throw NErr('Not Found', 404);
  }
}

Map<String, dynamic> req(String mode, {num short = 0}) => {'id': 9, 'mode': mode, 'price': 450, 'offer': 400, 'max_offer': 600, 'offer_max': 600, 'can_offer': true, 'short': short, 'deduct': 27,
  'category': 'car', 'vehicle': 'mini', 'pickup_km': 1.2, 'pickup_min': 4, 'km': 3.4, 'from_text': 'University Road', 'to_text': 'Hayatabad', 'from_lat': 34.0, 'from_lng': 71.5, 'to_lat': 33.99, 'to_lng': 71.45};

void main() {
  setUpAll(() => NReqScreen.testMode());
  Future<(Server, List<NReqResult?>)> open(WidgetTester t, Map<String, dynamic> r) async {
    t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3; addTearDown(t.view.reset);
    final s = Server(); NApi.fake = s.call; final out = <NReqResult?>[];
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () async {
      out.add(await Navigator.of(c).push<NReqResult>(MaterialPageRoute(builder: (_) => NReqScreen(start: {'base': 'x', 'tok': 'x', 'req': r}, pos: ValueNotifier<LatLng?>(const LatLng(34.01, 71.5))))));
    }, child: const Text('open')))))));
    await t.tap(find.text('open')); await t.pumpAndSettle(const Duration(milliseconds: 100));
    return (s, out);
  }

  testWidgets('Fixed fare: Accept wins → won with the trip', (t) async {
    final (s, out) = await open(t, req('fixed'));
    expect(find.text('Accept · Rs 450'), findsOneWidget);
    expect(find.text('Fixed Fare'), findsOneWidget);
    await t.tap(find.text('Accept · Rs 450')); await t.pump();
    await t.pump(const Duration(seconds: 1)); await t.pump(const Duration(seconds: 1)); await t.pumpAndSettle();
    expect(out.single?.act, 'won'); expect((out.single?.data as Map)['status'], 'accepted');
    expect(s.calls.any((c) => c.startsWith('POST /trips/9/take')), isTrue);
  });

  testWidgets('Fixed fare: another rider first → lost', (t) async {
    final (s, out) = await open(t, req('fixed')); s.claim = 'lost';
    await t.tap(find.text('Accept · Rs 450')); await t.pump();
    await t.pump(const Duration(seconds: 1)); await t.pump(const Duration(seconds: 2)); await t.pumpAndSettle();
    expect(out.single?.act, 'lost');
  });

  testWidgets('Fixed fare: higher offer chip → sent', (t) async {
    final (s, out) = await open(t, req('fixed'));
    expect(find.text('Rs 470'), findsOneWidget); expect(find.text('Rs 500'), findsOneWidget); expect(find.text('Rs 550'), findsOneWidget);
    await t.tap(find.text('Rs 500')); await t.pump(); await t.pump(const Duration(seconds: 1)); await t.pumpAndSettle();
    expect(out.single?.act, 'sent'); expect(s.calls.contains('POST /trips/9/offers {price: 500}'), isTrue);
  });

  testWidgets('Fixed fare: no answer in 15 s → skipped on the server', (t) async {
    final (s, out) = await open(t, req('fixed'));
    for (var i = 0; i < 17; i++) { await t.pump(const Duration(seconds: 1)); }
    await t.pumpAndSettle();
    expect(out.single?.act, 'skip'); expect(s.calls.contains('POST /trips/9/skip'), isTrue);
  });

  testWidgets('Fixed fare: Skip → skip', (t) async {
    final (s, out) = await open(t, req('fixed'));
    await t.tap(find.text('Skip')); await t.pumpAndSettle();
    expect(out.single?.act, 'skip'); expect(s.calls.contains('POST /trips/9/skip'), isTrue);
  });

  testWidgets('Top up needed: Accept does nothing, message shows', (t) async {
    final (s, out) = await open(t, req('fixed', short: 120));
    expect(find.text('Top Up Rs 120 to Accept This Ride'), findsOneWidget);
    await t.tap(find.text('Accept · Rs 450')); await t.pump();
    expect(out, isEmpty); expect(s.calls.any((c) => c.contains('/take')), isFalse);
  });

  testWidgets("Customer's offer: Accept → waiting → customer picks him → won", (t) async {
    final (s, out) = await open(t, req('offer'));
    expect(find.text("Customer's Offer"), findsOneWidget); expect(find.text('Your Amount'), findsOneWidget);
    await t.tap(find.text('Accept · Rs 400')); await t.pump(); await t.pump();
    expect(find.text('Offer Rs 400 Sent. Waiting for the Customer…'), findsOneWidget);
    s.chosen = true; await t.pump(const Duration(seconds: 3)); await t.pump(); await t.pumpAndSettle();
    expect(out.single?.act, 'won');
  });

  testWidgets("Customer's offer: another rider chosen → lost", (t) async {
    final (s, out) = await open(t, req('offer'));
    await t.tap(find.text('Rs 420')); await t.pump(); await t.pump();
    s.open = false; await t.pump(const Duration(seconds: 3)); await t.pump(); await t.pump(const Duration(seconds: 2)); await t.pumpAndSettle();
    expect(out.single?.act, 'lost');
  });

  testWidgets("Customer's offer: Your Amount in range → sent", (t) async {
    final (s, _) = await open(t, req('offer'));
    await t.tap(find.text('Your Amount')); await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '700'); await t.pump();
    expect(find.text('Enter an Amount in the Range'), findsOneWidget);
    await t.enterText(find.byType(TextField), '520'); await t.pump();
    await t.tap(find.text('Send Rs 520 to the Customer')); await t.pump(); await t.pump(const Duration(milliseconds: 600)); await t.pump();
    expect(s.calls.contains('POST /trips/9/offers {price: 520}'), isTrue);
    expect(find.text('Offer Rs 520 Sent. Waiting for the Customer…'), findsOneWidget);
  });

  testWidgets('Back button: request stays on Home (close, not skipped)', (t) async {
    final (s, out) = await open(t, req('fixed'));
    await t.binding.handlePopRoute(); await t.pumpAndSettle();
    expect(out.single?.act, 'close'); expect(s.calls.any((c) => c.contains('/skip')), isFalse);
  });
}
