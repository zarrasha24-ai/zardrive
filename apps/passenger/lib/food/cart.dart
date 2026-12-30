// Native food stage 3 (owner, 11 Dec 2026): the cart for restaurants that show their menu.
// One restaurant at a time, as on zarrasha.store: adding from another restaurant asks to clear the cart first.
import 'package:flutter/foundation.dart';

/// Money as zarrasha.store shows it: Rs 1,250 (no decimals when whole).
String rs(num v) {
  final whole = v == v.roundToDouble();
  final s = whole ? v.round().toString() : v.toStringAsFixed(2);
  final parts = s.split('.');
  final d = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
  return 'Rs $d${parts.length > 1 ? '.${parts[1]}' : ''}';
}

double num0(dynamic v) => double.tryParse('${v ?? 0}') ?? 0;

/// Price of a dish after the restaurant's own discount (percent or amount), never below 0.
double dishPrice(Map p) {
  final base = num0(p['price']);
  final d = num0(p['discount']);
  if (d <= 0) return base;
  final off = '${p['discount_type']}' == 'percent' ? base * d / 100 : d;
  return (base - off).clamp(0, base).toDouble();
}

/// What the menu shows as the price: a dish priced Rs 1 with a required size from Rs 219 shows "From Rs 220".
(double, bool) menuPrice(Map p) {
  final base = dishPrice(p);
  var add = 0.0;
  var from = false;
  for (final g in (p['variations'] is List ? p['variations'] as List : const []).whereType<Map>()) {
    final req = '${g['required']}' == 'on' || '${g['required']}' == '1' || g['required'] == true;
    final vals = (g['values'] is List ? g['values'] as List : const []).whereType<Map>().map((v) => num0(v['optionPrice'])).toList();
    if (!req || vals.isEmpty) continue;
    vals.sort();
    add += vals.first;
    if (vals.last > vals.first) from = true;
  }
  return (base + add, from);
}

/// Menu lines that are not food (a "Delivery Charges" item some restaurants keep in the menu) are not shown.
bool isFood(Map p) => !RegExp(r'^\s*delivery\s*charges?\s*$', caseSensitive: false).hasMatch('${p['name'] ?? ''}');

class CartChoice {
  final String group, label;
  final double price;
  const CartChoice(this.group, this.label, this.price);
}

class CartAddOn {
  final int id;
  final String name;
  final double price;
  final int qty;
  const CartAddOn(this.id, this.name, this.price, this.qty);
}

class CartLine {
  final Map<String, dynamic> dish;
  final List<CartChoice> choices;
  final List<CartAddOn> addOns;
  int qty;
  final String note; // Special Instructions for the restaurant
  CartLine(this.dish, this.choices, this.addOns, this.qty, {this.note = ''});

  String get name => '${dish['name'] ?? ''}';
  String get picture => '${dish['image_full_url'] ?? ''}';
  double get unit => dishPrice(dish) + choices.fold<double>(0, (s, c) => s + c.price);
  double get addOnTotal => addOns.fold<double>(0, (s, a) => s + a.price * a.qty);
  double get total => unit * qty + addOnTotal * qty;
  /// "Large · Extra Cheese ×1" under the name
  String get details => [...choices.map((c) => c.label), ...addOns.map((a) => a.qty > 1 ? '${a.name} ×${a.qty}' : a.name), if (note.isNotEmpty) 'Note: $note'].join(' · ');
  String get key => '${dish['id']}|${choices.map((c) => '${c.group}=${c.label}').join(',')}|${addOns.map((a) => '${a.id}x${a.qty}').join(',')}|$note';
}

class FoodCart extends ChangeNotifier {
  FoodCart._();
  static final FoodCart i = FoodCart._();

  Map<String, dynamic>? restaurant;
  final List<CartLine> lines = [];

  int get count => lines.fold(0, (s, l) => s + l.qty);
  double get itemsTotal => lines.fold<double>(0, (s, l) => s + l.total);
  bool get isEmpty => lines.isEmpty;
  int get restaurantId => int.tryParse('${restaurant?['id'] ?? 0}') ?? 0;

  /// false = the cart holds another restaurant's food (the screen asks before clearing)
  bool sameRestaurant(Map r) => restaurant == null || lines.isEmpty || '${restaurant!['id']}' == '${r['id']}';

  void add(Map<String, dynamic> r, CartLine line) {
    if (!sameRestaurant(r)) lines.clear();
    restaurant = r;
    final same = lines.where((l) => l.key == line.key);
    if (same.isNotEmpty) {
      same.first.qty += line.qty;
    } else {
      lines.add(line);
    }
    notifyListeners();
  }

  void setQty(CartLine l, int q) {
    if (q <= 0) {
      lines.remove(l);
    } else {
      l.qty = q;
    }
    if (lines.isEmpty) restaurant = null;
    notifyListeners();
  }

  void clear() {
    lines.clear();
    restaurant = null;
    notifyListeners();
  }
}
