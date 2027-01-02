// update nhm1: pictures of the app's own Home (drawn from what the web Home sends) at phone size (390 x 844), Roboto like Android,
// to be laid beside the web Home pictures for the 100% copy check.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zardrive_driver/nhome.dart';

Future<void> font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) { if (File(f).existsSync()) l.addFont(Future.value(ByteData.view(File(f).readAsBytesSync().buffer))); }
  await l.load();
}

void main() {
  setUpAll(() async {
    final r = Platform.environment['FONTS'] ?? 'fonts';
    await font('Roboto', ['$r/Roboto-Regular.ttf', '$r/Roboto-Medium.ttf', '$r/Roboto-SemiBold.ttf', '$r/Roboto-Bold.ttf', '$r/Roboto-ExtraBold.ttf', '$r/Roboto-Black.ttf']);
  });
  const num = {'online': '9', 'offline': '10', 'light-online': '11', 'light-offline': '12'};
  for (final name in num.keys) {
    testWidgets('home $name', (t) async {
      t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final spec = Map<String, dynamic>.from(jsonDecode(File('test/fixtures/nhome-$name.json').readAsStringSync()) as Map)..['mv'] = 0;   // still radar, like the web picture
      await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(fontFamily: 'Roboto', useMaterial3: true),
        home: Scaffold(backgroundColor: Colors.black, body: Stack(children: [NHome(spec: spec, onTap: (_, __) {})]))));
      await t.pump(const Duration(milliseconds: 100));
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/${num[name]}-home-$name.png'));
    });
  }
}
