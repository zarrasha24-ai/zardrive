// Native food screens (owner, 6 Dec 2026): the app reads food data straight from admin.zarrasha.com, the same API zarrasha.store uses.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

class FoodApi {
  static const String base = String.fromEnvironment('FOOD_API', defaultValue: 'https://admin.zarrasha.com/api/v1');
  // update aps2: the live app (zarrasha.store/go build) opens food pages from admin.zarrasha.com/store
  static const String web = String.fromEnvironment('FOOD_WEB', defaultValue: String.fromEnvironment('START_URL') == 'https://zarrasha.store/go' ? 'https://admin.zarrasha.com/store' : 'https://zarrasha.store');
  // Peshawar zones and centre (the same values zarrasha.store keeps on the phone); changed when the customer picks another location
  static String zoneIds = '[12,9]';
  static double lat = 34.0072373, lng = 71.5409946;
  static String place = 'Peshawar';
  static String logo = '';   // the business logo zarrasha.store shows at the top left (admin > business settings)

  /// Tests answer from saved files instead of the network.
  static Future<dynamic> Function(String path)? override;
  static ImageProvider Function(String url)? imageOverride;

  static final Map<String, dynamic> _cache = {};
  // the last categories and cuisines the Home loaded, for the ≡ menu on other food pages
  static List<Map<String, dynamic>> lastCats = [], lastCuisines = [];

  // the customer's zarrasha.store sign-in (read from the page when the native screens open; empty = signed out)
  static String token = '';
  /// Where the phone is now (set by the app; null = not available). Tests set it to a fixed point.
  static Future<(double, double)?> Function()? locate;
  /// Street address of a point, the same call zarrasha.store makes for Current Location.
  static Future<String> placeName(double lat, double lng) async {
    try {
      final j = await get('/config/geocode-api?lat=$lat&lng=$lng', fresh: true);
      final r = j is Map ? j['results'] : null;
      return r is List && r.isNotEmpty && r.first is Map ? '${r.first['formatted_address'] ?? ''}' : '';
    } catch (_) {
      return '';
    }
  }
  static bool get signedIn => token.isNotEmpty;
  /// Tests answer posts from here instead of the network.
  static Future<dynamic> Function(String path, Map<String, String> body)? postOverride;

  static Future<dynamic> get(String path, {bool fresh = false}) async {
    if (override != null) return override!(path);
    if (!fresh && _cache.containsKey(path)) return _cache[path];
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final rq = await c.getUrl(Uri.parse(base + path));
      rq.headers.set('Accept', 'application/json');
      rq.headers.set('zoneId', zoneIds);
      rq.headers.set('latitude', lat.toString());
      rq.headers.set('longitude', lng.toString());
      rq.headers.set('X-localization', 'en');
      if (token.isNotEmpty) rq.headers.set('Authorization', 'Bearer $token');
      final rs = await rq.close().timeout(const Duration(seconds: 20));
      final body = await rs.transform(utf8.decoder).join();
      if (rs.statusCode != 200) throw FoodError('The food list could not load. Please try again.');
      final j = jsonDecode(body);
      _cache[path] = j;
      return j;
    } on FoodError {
      rethrow;
    } catch (_) {
      throw FoodError('No connection. Check your internet and try again.');
    } finally {
      c.close();
    }
  }

  static void clearCache() => _cache.clear();

  /// Form post (the same fields zarrasha.store sends). Answers the server's JSON, also for 4xx answers that carry a message.
  static Future<dynamic> post(String path, Map<String, String> body) async {
    if (postOverride != null) return postOverride!(path, body);
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final rq = await c.postUrl(Uri.parse(base + path));
      rq.headers.set('Accept', 'application/json');
      rq.headers.set('Content-Type', 'application/x-www-form-urlencoded');
      rq.headers.set('zoneId', zoneIds);
      rq.headers.set('X-software-id', '33571750');
      if (token.isNotEmpty) rq.headers.set('Authorization', 'Bearer $token');
      rq.write(body.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}').join('&'));
      final rs = await rq.close().timeout(const Duration(seconds: 25));
      final txt = await rs.transform(utf8.decoder).join();
      if (rs.statusCode == 401) throw FoodError('Please sign in again.');
      try { return jsonDecode(txt); } catch (_) { throw FoodError('Could not send. Please try again.'); }
    } on FoodError {
      rethrow;
    } catch (_) {
      throw FoodError('No connection. Check your internet and try again.');
    } finally {
      c.close();
    }
  }

  static ImageProvider image(String url) => imageOverride != null ? imageOverride!(url) : NetworkImage(url);

  // ---- data used by the screens ----
  static Future<void> loadLogo() async {
    try { final j = await get('/config'); if (j is Map) logo = '${j['logo_full_url'] ?? ''}'; } catch (_) {}
  }
  static Future<List<Map<String, dynamic>>> cuisines() async => _list((await get('/cuisine'))['Cuisines']);
  static Future<List<Map<String, dynamic>>> categories() async =>
      _list(await get('/categories')).where((c) => '${c['parent_id']}' == '0').toList();
  static Future<List<Map<String, dynamic>>> banners() async => _list((await get('/banners'))['banners']);
  static Future<List<Map<String, dynamic>>> popular() async {
    final j = await get('/restaurants/popular?offset=1&limit=12&filter_data=all');
    return _list(j is List ? j : j['restaurants']);
  }
  static Future<List<Map<String, dynamic>>> allRestaurants() async =>
      _list((await get('/restaurants/get-restaurants/all?offset=1&limit=50&filter_data=all'))['restaurants']);
  static Future<List<Map<String, dynamic>>> latest() async {
    final j = await get('/restaurants/latest?offset=1&limit=50&filter_data=all');
    return _list(j is List ? j : j['restaurants']);
  }
  static Future<List<Map<String, dynamic>>> byCuisine(int id) async =>
      _list((await get('/cuisine/get_restaurants?cuisine_id=$id&offset=1&limit=50'))['restaurants']);
  static Future<List<Map<String, dynamic>>> byCategory(int id) async {
    final j = await get('/categories/restaurants/$id?offset=1&limit=50&type=all');
    return _list(j is List ? j : j['restaurants']);
  }
  static Future<List<Map<String, dynamic>>> categoryFoods(int id) async {
    final j = await get('/categories/products/$id?offset=1&limit=30&type=all');
    return _list(j is List ? j : j['products']);
  }
  static Future<List<Map<String, dynamic>>> searchFoods(String q) async =>
      _list((await get('/products/search?name=${Uri.encodeQueryComponent(q)}&offset=1&limit=30', fresh: true))['products']);

  // ---- stage 3: restaurant page, menu, order form ----
  static Future<Map<String, dynamic>> restaurant(Object idOrSlug) async {
    final j = await get('/restaurants/details/$idOrSlug');
    return j is Map ? Map<String, dynamic>.from(j) : <String, dynamic>{};
  }
  static Future<List<Map<String, dynamic>>> menu(int restaurantId) async {
    final j = await get('/products/latest?restaurant_id=$restaurantId&category_id=0&offset=1&limit=100&type=all');
    return _list(j is List ? j : j['products']);
  }
  static Future<List<Map<String, dynamic>>> allCategories() async => _list(await get('/categories'));
  /// Admin switch "Show menu to customers": 'menu' or 'form'. If it cannot be read, the order form shows (as on zarrasha.store).
  static Future<String> orderMode(int restaurantId) async {
    for (var i = 0; i < 2; i++) {
      try {
        final j = await get('/zr/request/flags?ids=$restaurantId', fresh: true);
        final m = j is Map && j['ok'] == true && j['mode'] is Map ? '${j['mode']['$restaurantId'] ?? ''}' : '';
        if (m.isNotEmpty) return m == 'menu' ? 'menu' : 'form';
      } catch (_) {}
    }
    return 'form';
  }
  /// Delivery charge estimate for the order form: {km, fee, area} or null.
  static Future<Map<String, dynamic>?> quote(int restaurantId, double lat, double lng) async {
    try {
      final j = await get('/zr/request/quote?restaurant_id=$restaurantId&latitude=$lat&longitude=$lng', fresh: true);
      return j is Map && j['ok'] == true ? Map<String, dynamic>.from(j) : null;
    } catch (_) {
      return null;
    }
  }
  static Future<List<Map<String, dynamic>>> addresses() async {
    if (!signedIn && override == null) return [];
    final j = await get('/customer/address/list', fresh: true);
    return _list(j is Map ? j['addresses'] : j).where((a) => '${a['address'] ?? ''}'.isNotEmpty && a['latitude'] != null && a['longitude'] != null).toList();
  }
  static Future<Map<String, dynamic>> customer() async {
    if (!signedIn && override == null) return {};
    final j = await get('/customer/info', fresh: true);
    return j is Map ? Map<String, dynamic>.from(j) : {};
  }

  static List<Map<String, dynamic>> _list(dynamic v) =>
      v is List ? v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];
}

class FoodError implements Exception {
  final String message;
  FoodError(this.message);
  @override
  String toString() => message;
}

/// Helpers that read restaurant fields the same way zarrasha.store shows them.
class R {
  static String name(Map r) => '${r['name'] ?? ''}'.trim();
  static String cover(Map r) => '${r['cover_photo_full_url'] ?? ''}';
  static String logo(Map r) => '${r['logo_full_url'] ?? ''}';
  static bool open(Map r) => '${r['open']}' == '1' && r['active'] != false;
  static double rating(Map r) => double.tryParse('${r['avg_rating'] ?? 0}') ?? 0;
  static String minutes(Map r) {
    final m = RegExp(r'^(\d+)').firstMatch('${r['delivery_time'] ?? ''}');
    return m == null ? '' : 'From ${m.group(1)} min';
  }
  static String cuisines(Map r) {
    final c = r['cuisine'];
    if (c is! List) return '';
    return c.whereType<Map>().map((x) => '${x['name']}').where((s) => s.isNotEmpty).join(', ');
  }
  static String opensAt(Map r) {
    final t = '${r['current_opening_time'] ?? ''}';
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(t);
    if (m == null) return 'Closed Now';
    final h = int.parse(m.group(1)!), mi = m.group(2)!;
    return 'Open at ${(h + 11) % 12 + 1}:$mi ${h < 12 ? 'AM' : 'PM'}';
  }
}
