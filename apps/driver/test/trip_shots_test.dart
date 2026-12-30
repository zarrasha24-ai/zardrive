// update ntv1: pictures of the app's own trip screens at phone size (390 x 844), for the screen-by-screen check.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:zardrive_driver/ntrip.dart';

Future<void> font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) { l.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer))); }
  await l.load();
}

Map<String, dynamic> trip(String st, {bool code = false, num tip = 0}) => {
  'id': 4821, 'status': st, 'mode': 'fixed', 'fare': 420, 'offer': 380, 'tip': tip, 'km': 6.4, 'wallet_taken': 52.5, 'booking_charge': 0, 'res_due': 0,
  'from_text': 'University Town, Arbab Road, Peshawar', 'to_text': 'Hayatabad Phase 3, Peshawar', 'from_lat': 34.0050, 'from_lng': 71.4960, 'to_lat': 33.9900, 'to_lng': 71.4480,
  'has_code': code, 'cash_note': st == 'started' ? 1000 : 0, 'note': st == 'accepted' ? 'Near The Blue Gate' : null,
  'passenger': {'name': 'Ahmad Khan', 'rating': 4.8, 'phone': '+923000000000'},
};

void main() {
  setUpAll(() async {
    final r = Platform.environment['FONTS'] ?? 'fonts';
    await font('Roboto', ['$r/Roboto-Regular.ttf', '$r/Roboto-Bold.ttf', '$r/Roboto-ExtraBold.ttf', '$r/Roboto-Black.ttf']);
    await font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    NTripScreen.testMode();
  });
  final shots = <String, Map<String, dynamic>>{
    '1-proceed-to-pickup': {'trip': trip('accepted')},
    '2-waiting-start-code': {'trip': trip('arrived', code: true)},
    '3-trip-in-progress': {'trip': trip('started')},
    '4-collect-cash': {'trip': trip('completed', tip: 50)},
    '5-rate-customer': {'trip': trip('completed'), 'stage': 'rate', 'block': {'n': 1, 'max': 3}},
  };
  shots.forEach((name, start) {
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(fontFamily: 'Roboto', colorSchemeSeed: const Color(0xFF111418), useMaterial3: true),
        home: NTripScreen(start: {'base': 'http://127.0.0.1:9', 'tok': 'x', 'nav': {'from': 'https://maps.google.com', 'to': 'https://maps.google.com'}, ...start}, toPage: (a, [d]) async {}, pos: ValueNotifier<LatLng?>(const LatLng(34.01, 71.50)))));
      await t.pump(const Duration(milliseconds: 300));
      await expectLater(find.byType(NTripScreen), matchesGoldenFile('goldens/$name.png'));
      await t.pumpWidget(const SizedBox());
    });
  });
}
