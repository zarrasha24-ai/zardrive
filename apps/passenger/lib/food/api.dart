// Native food screens (owner, 6 Dec 2026): the app reads food data straight from admin.zarrasha.com, the same API zarrasha.store uses.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

class FoodApi {
  static const String base = String.fromEnvironment('FOOD_API', defaultValue: 'https://admin.zarrasha.com/api/v1');
  static const String web = String.fromEnvironment('FOOD_WEB', defaultValue: 'https://zarrasha.store');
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
