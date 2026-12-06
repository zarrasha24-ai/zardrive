// Pictures of the native food screens at phone size (390 x 844), for the side-by-side check with zarrasha.store.
// The food data and pictures are saved by the workflow just before this test (test/fixtures); nothing here calls the network.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zardrive/food/api.dart';
import 'package:zardrive/food/home.dart';
import 'package:zardrive/food/lists.dart';
import 'package:zardrive/food/search.dart';
import 'package:zardrive/food/ui.dart';

String key(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_');

Future<void> loadFonts() async {
  final rubik = FontLoader('Rubik');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold', 'Black']) {
    final f = File('assets/fonts/Rubik-$w.ttf');
    if (f.existsSync()) rubik.addFont(Future.value(ByteData.view(Uint8List.fromList(f.readAsBytesSync()).buffer)));
  }
  await rubik.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '';
  final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final l = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.view(Uint8List.fromList(icons.readAsBytesSync()).buffer)));
    await l.load();
  }
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 3; i++) {
    await t.pump(const Duration(milliseconds: 200));
    await t.runAsync(() async {
      for (final el in find.byType(Image).evaluate()) {
        final img = el.widget as Image;
        try { await precacheImage(img.image, el); } catch (_) {}
      }
    });
  }
  await t.pump(const Duration(milliseconds: 300));
}

final Map<String, List<Map<String, String>>> words = {};

Future<void> shot(WidgetTester t, String name) async {
  await expectLater(find.byKey(const ValueKey('phone')), matchesGoldenFile('goldens/$name.png'));
  // every word on the screen with its colour, size and weight, for the check against the website
  final l = <Map<String, String>>[];
  for (final el in find.byType(RichText).evaluate()) {
    final rt = el.widget as RichText;
    final st = rt.text.style;
    final txt = rt.text.toPlainText().trim();
    if (txt.isEmpty || txt.length > 80) continue;
    final c = st?.color;
    l.add({'t': txt, 'color': c == null ? '' : 'rgb(${(c.r * 255).round()}, ${(c.g * 255).round()}, ${(c.b * 255).round()})', 'size': '${st?.fontSize ?? ''}', 'weight': '${st?.fontWeight?.value ?? ''}', 'family': '${st?.fontFamily ?? ''}'});
  }
  words[name] = l;
  Directory('test/goldens').createSync(recursive: true);
  File('test/goldens/app-words.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(words));
}

Future<void> scroll(WidgetTester t, double dy) async {
  await t.drag(find.byType(Scrollable).first, Offset(0, -dy));
  await settle(t);
}

void main() {
  setUpAll(() async {
    await loadFonts();
    FoodApi.override = (path) async {
      final f = File('test/fixtures/${key(path)}.json');
      if (!f.existsSync()) throw FoodError('No saved data for $path');
      return jsonDecode(f.readAsStringSync());
    };
    FoodApi.imageOverride = (url) {
      final f = File('test/fixtures/img/${key(url)}');
      return f.existsSync() ? MemoryImage(f.readAsBytesSync()) : const AssetImage('missing.png') as ImageProvider;
    };
  });

  final nav = FoodNav(web: (_) {}, ride: () {});

  Future<void> show(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(780, 1688);
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(
      key: const ValueKey('phone'),
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(fontFamily: FC.font, useMaterial3: true), home: w),
    ));
    await settle(t);
  }

  testWidgets('home', (t) async {
    await show(t, FoodHome(nav: nav));
    await shot(t, '1-home-a');
    await scroll(t, 640);
    await shot(t, '1-home-b');
    await scroll(t, 640);
    await shot(t, '1-home-c');
    await scroll(t, 640);
    await shot(t, '1-home-d');
  });

  testWidgets('cuisine list', (t) async {
    await show(t, RestaurantListScreen(title: 'Cuisine Restaurant', load: () => FoodApi.byCuisine(6), nav: nav));
    await shot(t, '2-cuisine-list');
  });

  testWidgets('categories', (t) async {
    final cats = await FoodApi.categories();
    await show(t, CircleGridScreen(title: 'Choose Your Favourite Category', items: cats, nav: nav, kind: 'category'));
    await shot(t, '3-categories');
  });

  testWidgets('category page', (t) async {
    await show(t, CategoryScreen(id: 3, name: 'Burgers', nav: nav));
    await shot(t, '7-category-burgers');
  });

  testWidgets('cuisines page', (t) async {
    final cu = await FoodApi.cuisines();
    await show(t, CircleGridScreen(title: 'Cuisines', items: cu, nav: nav, kind: 'cuisine'));
    await shot(t, '8-cuisines');
  });

  testWidgets('menu', (t) async {
    await show(t, FoodHome(nav: nav));
    await t.tap(find.byTooltip('Menu'));
    await settle(t);
    await shot(t, '6-menu');
    await t.tap(find.text('Categories').last);
    await settle(t);
    await shot(t, '6-menu-categories');
  });

  testWidgets('search', (t) async {
    await show(t, FoodSearch(nav: nav, start: 'pizza'));
    await shot(t, '4-search-foods');
    await t.tap(find.text('Restaurants'));
    await settle(t);
    await shot(t, '5-search-restaurants');
  });
}
