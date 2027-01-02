// update nhm1: the app's own Home hands every tap back to the same web button, moves the radar for 10 seconds only, and never breaks
// on an unexpected or half-empty message from the page.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zardrive_driver/nhome.dart';

Map<String, dynamic> load(String n) => Map<String, dynamic>.from(jsonDecode(File('test/fixtures/nhome-$n.json').readAsStringSync()) as Map);

Future<List<List<Object>>> pumpHome(WidgetTester t, Map<String, dynamic> spec) async {
  t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final taps = <List<Object>>[];
  await t.pumpWidget(MaterialApp(home: Scaffold(backgroundColor: Colors.black, body: Stack(children: [NHome(spec: spec, onTap: (s, k) => taps.add([s, k]))]))));
  await t.pump();
  return taps;
}

Offset mid(Map<String, dynamic> spec, String k, {String? text}) {
  final b = (spec['b'] as List).cast<Map>().firstWhere((b) => b['k'] == k && (text == null || b['s'] == text));
  final r = (b['r'] as List).map((v) => (v as num).toDouble()).toList();
  return Offset(r[0] + r[2] / 2, r[1] + r[3] / 2);
}

void main() {
  testWidgets('menu opens the web menu', (t) async {
    final s = load('online'); final taps = await pumpHome(t, s);
    await t.tapAt(mid(s, 'menu'));
    expect(taps, [['.h3-top .h3-mb', false]]);
  });
  testWidgets('km buttons keep the Home and press the same web button', (t) async {
    final s = load('online'); final taps = await pumpHome(t, s);
    await t.tapAt(mid(s, 'btn', text: '4 km'));
    await t.tapAt(mid(s, 'btn', text: '1 km'));
    expect(taps, [['#mhMap .rdg button[data-rdr="4"]', true], ['#mhMap .rdg button[data-rdr="1"]', true]]);
  });
  testWidgets('Add a Place card opens Add a Place', (t) async {
    final s = load('online'); final taps = await pumpHome(t, s);
    await t.tapAt(mid(s, 'tap'));
    expect(taps, [['#mhMap .rdl a.jr', false]]);
  });
  testWidgets('GO starts duty', (t) async {
    final s = load('offline'); final taps = await pumpHome(t, s);
    await t.tapAt(mid(s, 'go'));
    expect(taps, [['.rdgo', false]]);
  });
  testWidgets('tapping the empty radar does nothing', (t) async {
    final s = load('online'); final taps = await pumpHome(t, s);
    await t.tapAt(const Offset(60, 450));
    expect(taps, isEmpty);
  });
  testWidgets('radar moves 10 seconds only, then stands still', (t) async {
    final s = load('online')..['mv'] = 1;
    await pumpHome(t, s);
    expect(t.hasRunningAnimations, isTrue);
    await t.pump(const Duration(seconds: 5));
    expect(t.hasRunningAnimations, isTrue);
    await t.pump(const Duration(seconds: 6));
    expect(t.hasRunningAnimations, isFalse);
  });
  testWidgets('no movement when the page says still (battery)', (t) async {
    await pumpHome(t, load('online')..['mv'] = 0);
    expect(t.hasRunningAnimations, isFalse);
  });
  testWidgets('updates in place: online to offline and back', (t) async {
    final on = load('online'), off = load('offline');
    final key = GlobalKey();
    t.view.physicalSize = const Size(1170, 2532); t.view.devicePixelRatio = 3; addTearDown(t.view.reset);
    Widget w(Map<String, dynamic> s) => MaterialApp(home: Scaffold(body: Stack(children: [NHome(key: key, spec: s, onTap: (_, __) {})])));
    for (final s in [on, off, on, off]) { await t.pumpWidget(w(s)); await t.pump(); }
    expect(find.text('GO'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('half-empty or odd messages never break the screen', (t) async {
    for (final s in <Map<String, dynamic>>[
      {'cmd': 'nhome', 'show': 1},
      {'cmd': 'nhome', 'show': 1, 'b': [{'k': 'text'}], 'svg': {'p': [{'t': 'path', 'd': 'M1'}]}},
      {'cmd': 'nhome', 'show': 1, 'b': [{'k': 'top', 'r': [0, 0, 390, 58], 'bg': 'nonsense', 'sh': 'x'}], 'svg': {'x': 'a', 'p': [{'t': 'circle', 'rr': 'x', 'st': 'rgb(1,2)'}]}},
    ]) {
      await pumpHome(t, s);
      expect(t.takeException(), isNull);
    }
  });
  test('colours, shadows and gradients read like the web page', () {
    expect(cssColor('rgb(46, 125, 50)'), const Color(0xFF2E7D32));
    expect(cssColor('rgba(255, 255, 255, 0.18)')!.a, closeTo(0.18, 0.01));
    expect(cssColor('rgba(0, 0, 0, 0)'), isNull);
    expect(cssColor('none'), isNull);
    expect(cssShadows('rgba(67, 160, 71, 0.16) 0px 0px 0px 12px, rgba(0, 0, 0, 0.5) 0px 14px 30px 0px').length, 2);
    expect(cssGradient('linear-gradient(145deg, rgb(76, 175, 80), rgb(46, 125, 50))'), isNotNull);
  });
  testWidgets('Light Mode: same taps, page colour behind the radar', (t) async {
    final s = load('light-offline'); final taps = await pumpHome(t, s);
    expect(s['bg'], isNot('rgba(0, 0, 0, 0)'));
    await t.tapAt(mid(s, 'go'));
    await t.tapAt(mid(s, 'btn', text: '5 km'));
    expect(taps, [['.rdgo', false], ['#mhMap .rdg button[data-rdr="5"]', true]]);
  });
}
