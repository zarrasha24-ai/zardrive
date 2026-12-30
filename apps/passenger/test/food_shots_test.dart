// Pictures of the native food screens at phone size (390 x 844), for the side-by-side check with zarrasha.store.
// The food data and pictures are saved by the workflow just before this test (test/fixtures); nothing here calls the network.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zardrive/food/api.dart';
import 'package:zardrive/food/cart.dart';
import 'package:zardrive/food/order_form.dart';
import 'package:zardrive/food/restaurant.dart';
import 'package:zardrive/food/home.dart';
import 'package:zardrive/food/lists.dart';
import 'package:zardrive/food/search.dart';
import 'package:zardrive/food/ui.dart';

bool signedInTest = false;
// 1 x 1 transparent PNG
final Uint8List blank = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=');
Map<String, dynamic> picks() => File('test/fixtures/picks.json').existsSync() ? jsonDecode(File('test/fixtures/picks.json').readAsStringSync()) : {'menu': 39, 'form': 39};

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
      // stage 3: a made-up test customer (no real customer data in the pictures)
      if (path.startsWith('/customer/')) {
        if (!signedInTest) throw FoodError('Please sign in again.');
        if (path.startsWith('/customer/address/list')) {
          return {'addresses': [
            {'id': 1, 'address_type': 'home', 'address': 'Street 4, University Town, Peshawar', 'house': '12', 'latitude': '34.0050', 'longitude': '71.4960'},
            {'id': 2, 'address_type': 'office', 'address': 'Saddar Road, Peshawar Cantt', 'latitude': '34.0030', 'longitude': '71.5400'},
          ]};
        }
        return {'f_name': 'Test', 'l_name': 'Customer', 'phone': '03001234567'};
      }
      if (path.startsWith('/zr/request/quote')) {
        final f = File('test/fixtures/quote.json');
        return f.existsSync() ? jsonDecode(f.readAsStringSync()) : {'ok': true, 'km': 3.4, 'fee': 150};
      }
      final f = File('test/fixtures/${key(path)}.json');
      if (!f.existsSync()) throw FoodError('No saved data for $path');
      return jsonDecode(f.readAsStringSync());
    };
    FoodApi.imageOverride = (url) {
      final f = File('test/fixtures/img/${key(url)}');
      return f.existsSync() && f.lengthSync() > 0 ? MemoryImage(f.readAsBytesSync()) : MemoryImage(blank);   // a picture that could not be saved shows the grey box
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

  // ---- stage 3 (owner, 11 Dec 2026): restaurant page, order form, menu, food details, cart, checkout ----
  testWidgets('order form signed out', (t) async {
    signedInTest = false; FoodApi.token = '';
    final r = await FoodApi.restaurant(picks()['form']);
    await show(t, OrderFormScreen(restaurant: r, nav: nav));
    await shot(t, '9-form-a-signed-out');
  });

  testWidgets('order form signed in', (t) async {
    signedInTest = true; FoodApi.token = 'test';
    final r = await FoodApi.restaurant(picks()['form']);
    await show(t, OrderFormScreen(restaurant: r, nav: nav));
    await t.enterText(find.byType(TextField).first, '2 plates special haleem\n4 naan, 1 raita');
    await settle(t);
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(t);
    await shot(t, '9-form-b-signed-in');
    await scroll(t, 400);
    await shot(t, '9-form-c-charge');
    await t.drag(find.byType(Scrollable).first, const Offset(0, 900));
    await settle(t);
    await t.tap(find.textContaining('Order Already Placed'));
    await settle(t);
    await shot(t, '9-form-d-already-placed');
    signedInTest = false; FoodApi.token = '';
  });

  testWidgets('menu page', (t) async {
    FoodCart.i.clear();
    final r = await FoodApi.restaurant(picks()['menu']);
    await show(t, MenuScreen(r: r, nav: nav));
    await shot(t, '10-menu-a');
    await scroll(t, 500);
    await shot(t, '10-menu-b');
  });

  testWidgets('food details and cart', (t) async {
    FoodCart.i.clear();
    final r = await FoodApi.restaurant(picks()['menu']);
    final dishes = (await FoodApi.menu(int.parse('${r['id']}'))).where(isFood).toList();
    // a dish with sizes or add-ons if there is one
    final withExtras = dishes.where((d) => (d['add_ons'] is List && (d['add_ons'] as List).isNotEmpty) || (d['variations'] is List && (d['variations'] as List).isNotEmpty)).toList();
    final d = withExtras.isNotEmpty ? withExtras.first : dishes.first;
    final adds = d['add_ons'] is List ? (d['add_ons'] as List).whereType<Map>().toList() : <Map>[];
    final vars = d['variations'] is List ? (d['variations'] as List).whereType<Map>().where((v) => v['values'] is List).toList() : <Map>[];
    await show(t, Scaffold(backgroundColor: const Color(0x99000000), body: Align(alignment: Alignment.bottomCenter, child: Material(
      color: Colors.white, shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      child: DishSheet(r: r, d: d, preset: {for (final v in vars) '${v['name']}': {0}}, presetAddOns: adds.isNotEmpty ? {int.tryParse('${adds.first['id']}') ?? 0: 1} : null),
    ))));
    await shot(t, '11-food-details');
    // two lines in the cart
    FoodCart.i.add(r, CartLine(d, [for (final v in vars) CartChoice('${v['name']}', '${(v['values'] as List).first['label']}', num0((v['values'] as List).first['optionPrice']))],
        adds.isNotEmpty ? [CartAddOn(int.tryParse('${adds.first['id']}') ?? 0, '${adds.first['name']}', num0(adds.first['price']), 1)] : [], 2));
    if (dishes.length > 1) {
      final d2 = dishes.firstWhere((x) => x != d);
      final v2 = d2['variations'] is List ? (d2['variations'] as List).whereType<Map>().where((v) => v['values'] is List && (v['values'] as List).isNotEmpty).toList() : <Map>[];
      FoodCart.i.add(r, CartLine(d2, [for (final v in v2) CartChoice('${v['name']}', '${(v['values'] as List).first['label']}', num0((v['values'] as List).first['optionPrice']))], const [], 1));
    }
    await show(t, CartScreen(nav: nav));
    await shot(t, '12-cart');
    signedInTest = true; FoodApi.token = 'test';
    await show(t, CheckoutScreen(nav: nav));
    await shot(t, '13-checkout-a');
    await scroll(t, 500);
    await shot(t, '13-checkout-b');
    signedInTest = false; FoodApi.token = '';
    await show(t, MenuScreen(r: r, nav: nav));
    await shot(t, '10-menu-c-cart-bar');
    FoodCart.i.clear();
    await show(t, CartScreen(nav: nav));
    await shot(t, '14-cart-empty');
  });
}
