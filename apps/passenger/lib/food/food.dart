// Native food screens entry (beta app only: FOOD_NATIVE=1). Owner, 6 Dec 2026: food screens built in Flutter, copied from zarrasha.store.
import 'package:flutter/material.dart';

import 'home.dart';
import 'ui.dart';

export 'ui.dart' show FoodNav;

const bool foodNativeOn = String.fromEnvironment('FOOD_NATIVE') == '1';

class FoodNative {
  static bool _open = false;

  /// zarrasha.store home addresses open the native Home; every other food page stays on the web for now (stage 2).
  static bool isHome(Uri u) =>
      (((u.host == 'zarrasha.store' || u.host == 'www.zarrasha.store') && (u.path == '/home' || u.path == '/' || u.path.isEmpty)) ||
          // update aps1: the store copy on admin.zarrasha.com (/store, beta /beta/store) that the apps now use
          (u.host == 'admin.zarrasha.com' && RegExp(r'^/(beta/)?store(/home)?/?$').hasMatch(u.path))) &&
      !u.queryParameters.containsKey('cart');

  static Future<void> open(BuildContext context, FoodNav nav) async {
    if (_open) return;
    _open = true;
    try {
      await Navigator.of(context).push(MaterialPageRoute(settings: const RouteSettings(name: 'foodHome'), builder: (_) => FoodHome(nav: nav)));
    } finally {
      _open = false;
    }
  }
}
