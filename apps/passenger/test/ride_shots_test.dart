// update ctv1: pictures of the customer app's own ride screens at phone size (390 x 844), for the screen-by-screen check.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zardrive/ctrip.dart';

Future<void> font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) { l.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer))); }
  await l.load();
}

Map<String, dynamic> trip(String st, {Map<String, dynamic> x = const {}}) => {
  'id': 4821, 'status': st, 'mode': 'fixed', 'fare': 420, 'offer': 380, 'km': 6.4, 'ride_minutes': 18, 'pickup_min': st == 'accepted' ? 6 : 0, 'eta_min': 14,
  'from_text': 'University Town, Arbab Road, Peshawar', 'to_text': 'Hayatabad Phase 3, Peshawar', 'from_lat': 34.0050, 'from_lng': 71.4960, 'to_lat': 33.9900, 'to_lng': 71.4480,
  'start_code': '4827', 'vehicle': 'mini',
  'driver': {'name': 'Imran Ali', 'rating': 4.9, 'trips': 1284, 'phone': '+923000000000', 'make': 'Suzuki Alto', 'colour': 'White', 'plate': 'LEB-1234', 'lat': 34.012, 'lng': 71.505, 'loc_age': 10},
  ...x,
};

void main() {
  setUpAll(() async {
    final r = Platform.environment['FONTS'] ?? 'fonts';
    await font('Roboto', ['$r/Roboto-Regular.ttf', '$r/Roboto-Bold.ttf', '$r/Roboto-ExtraBold.ttf', '$r/Roboto-Black.ttf']);
    await font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    CTripScreen.testMode();
  });
  final shots = <String, Map<String, dynamic>>{
    '1-rider-on-the-way': {'trip': trip('accepted')},
    '2-rider-arrived-code': {'trip': trip('arrived')},
    '3-trip-in-progress': {'trip': trip('started', x: {'arrive_at': '7:42 PM'})},
    '4-pay-tip-rate': {'trip': trip('completed')},
  };
  shots.forEach((name, start) {
    testWidgets(name, (t) async {
      t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(fontFamily: 'Roboto', colorSchemeSeed: const Color(0xFFC8102E), useMaterial3: true),
        home: CTripScreen(start: {'base': 'http://127.0.0.1:9', 'tok': 'x', 'msg_seen': 0, 'done_ok': true, ...start}, toPage: (a, [d]) async {})));
      await t.pump(const Duration(milliseconds: 300));
      await expectLater(find.byType(CTripScreen), matchesGoldenFile('goldens/$name.png'));
      await t.pumpWidget(const SizedBox());
    });
  });
}
