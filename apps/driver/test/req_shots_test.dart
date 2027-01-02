// update nrq1: pictures of the app's own ride request screen at phone size (390 x 844), for the screen-by-screen check.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
import 'package:zardrive_driver/nreq.dart';
import 'package:zardrive_driver/ntrip.dart' show NApi;

Future<void> font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) { l.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer))); }
  await l.load();
}

Map<String, dynamic> req(String mode, {num short = 0, bool first = false}) => {
  'id': 5120, 'mode': mode, 'price': 450, 'offer': 400, 'max_offer': 600, 'offer_max': 600, 'can_offer': true, 'deduct': 27, 'short': short,
  'category': 'car', 'vehicle': 'mini', 'pickup_km': 1.2, 'pickup_min': 4, 'km': 3.4, 'trip_min': 9, 'customer_stars': 4.8, 'customer_trips': 23,
  'from_text': 'University Road, Near Board Bazaar Bus Stop, Peshawar', 'to_text': 'Hayatabad Phase 3, Sector F-7, Peshawar',
  'from_lat': 34.0050, 'from_lng': 71.4960, 'to_lat': 33.9900, 'to_lng': 71.4480, if (first) 'first_left': 18,
};

void main() {
  setUpAll(() async {
    final r = Platform.environment['FONTS'] ?? 'fonts';
    await font('Roboto', ['$r/Roboto-Regular.ttf', '$r/Roboto-Bold.ttf', '$r/Roboto-ExtraBold.ttf', '$r/Roboto-Black.ttf']);
    await font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    NReqScreen.testMode();
    NApi.fake = (m, p, b) async => p == '/route' ? {'geometry': ''} : {};
  });
  final shots = <String, Map<String, dynamic>>{
    '6-request-fixed-fare': req('fixed'),
    '7-request-customer-offer': req('offer', first: true),
    '8-request-top-up-needed': req('fixed', short: 120),
  };
  shots.forEach((name, r) {
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(fontFamily: 'Roboto', colorSchemeSeed: const Color(0xFF111418), useMaterial3: true),
        home: NReqScreen(start: {'base': 'http://127.0.0.1:9', 'tok': 'x', 'req': r}, pos: ValueNotifier<LatLng?>(const LatLng(34.012, 71.51)))));
      await t.pump(const Duration(milliseconds: 300));
      await expectLater(find.byType(NReqScreen), matchesGoldenFile('goldens/$name.png'));
      await t.pumpWidget(const SizedBox());
    });
  });
}
