// Native food screens: the zarrasha.store look (Rubik, logo red, rounded cards) shared by every food screen.
import 'package:flutter/material.dart';

import 'api.dart';
import 'cart.dart';
import 'restaurant.dart';

class FC {
  static const red = Color(0xFFCC021B);
  static const ink = Color(0xFF111827);
  static const grey = Color(0xFF6B7280);    // card lines on zarrasha.store
  static const slate = Color(0xFF65748B);   // small grey words (Quick order line, bottom bar)
  static const soft = Color(0x1ACC021B);    // logo red at 10% (letter circles, pink boxes)
  static const title = Color(0xFF141313);   // page titles
  static const body = Color(0xFF4B566B);    // list words on the lists pages
  static const line = Color(0xFFE5E7EB);
  static const pink = Color(0x14CC021B);    // logo red at 8% (active bottom item)
  static const yellow = Color(0xFFF8C63D);
  static const page = Color(0xFFFCFCFC);
  static const font = 'Rubik';
  static TextStyle t(double size, {FontWeight w = FontWeight.w400, Color c = ink, double? h}) =>
      TextStyle(fontFamily: font, fontSize: size, fontWeight: w, color: c, height: h);
}

/// What a food screen asks the app to do outside the native screens (open a web page, open ZarRide).
class FoodNav {
  final void Function(String url) web;
  final VoidCallback ride;
  final void Function(String url)? outside;   // WhatsApp and other apps
  final bool signedIn;   // the customer is signed in on zarrasha.store (read from the page before the native Home opens)
  const FoodNav({required this.web, required this.ride, this.outside, this.signedIn = false});
  void open(String url) => outside != null ? outside!(url) : web(url);
  void page(String path) => web(FoodApi.web + path);
}

/// Red top bar: Back (or logo), Peshawar, menu.
class FoodTopBar extends StatelessWidget {
  final bool back;
  final FoodNav nav;
  const FoodTopBar({super.key, required this.back, required this.nav});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: Row(children: [
        const SizedBox(width: 12),
        if (back)
          IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 22), tooltip: 'Back')
        else
          Padding(
            padding: const EdgeInsets.only(left: 14, right: 4),
            // the site's header mark: a small darker-red square with an outlined white Z
            child: Container(width: 20, height: 20, color: const Color(0xFFB8121E), alignment: Alignment.center,
                child: Stack(alignment: Alignment.center, children: [
                  Text('Z', style: TextStyle(fontFamily: 'serif', fontSize: 17, fontWeight: FontWeight.w700, height: 1,
                      foreground: Paint()..style = PaintingStyle.stroke..strokeWidth = 2.2..color = Colors.white)),
                  Text('Z', style: TextStyle(fontFamily: 'serif', fontSize: 17, fontWeight: FontWeight.w700, height: 1, color: const Color(0xFFB8121E))),
                ])),
          ),
        const SizedBox(width: 18),
        const Icon(Icons.location_on, color: Colors.white, size: 18),
        const SizedBox(width: 6),
        Text(FoodApi.place, style: FC.t(13.5, w: FontWeight.w700, c: Colors.white)),
        const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 20),
        const Spacer(),
        IconButton(onPressed: () => Scaffold.of(context).openEndDrawer(), icon: const Icon(Icons.menu_rounded, color: Colors.white, size: 26), tooltip: 'Menu'),
        const SizedBox(width: 6),
      ]),
    );
  }
}

class FoodSearchBox extends StatelessWidget {
  final VoidCallback onTap;
  const FoodSearchBox({super.key, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 42, margin: const EdgeInsets.fromLTRB(16, 6, 16, 12), padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            const Icon(Icons.search_rounded, color: Color(0xFF4B5563), size: 19),
            const SizedBox(width: 8),
            Text('Search restaurants or dishes', style: FC.t(13.5, c: FC.grey)),
          ]),
        ),
      );
}

/// Bottom bar: Home, Cart, Ride (round, in the middle), Orders, Account.
class FoodBottomBar extends StatelessWidget {
  final FoodNav nav;
  final bool homeOn;
  const FoodBottomBar({super.key, required this.nav, this.homeOn = true});

  Widget _it(IconData i, String l, bool on, VoidCallback f) => Expanded(
        child: InkWell(
          onTap: f,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            decoration: BoxDecoration(color: on ? FC.pink : Colors.transparent, borderRadius: BorderRadius.circular(12)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(i, color: on ? FC.red : FC.slate, size: 22),
              const SizedBox(height: 2),
              Text(l, style: FC.t(11, w: on ? FontWeight.w800 : FontWeight.w600, c: on ? FC.red : FC.slate)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 72,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          top: 10,
          child: Container(
            decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
                boxShadow: [BoxShadow(color: Color(0x1A101828), blurRadius: 12, offset: Offset(0, -2))]),
            child: Row(children: [
              _it(Icons.home_rounded, 'Home', homeOn, () => Navigator.of(context).popUntil((r) => r.isFirst || r.settings.name == 'foodHome')),
              _it(Icons.shopping_cart_outlined, FoodCart.i.count > 0 ? 'Cart (${FoodCart.i.count})' : 'Cart', false,
                  () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CartScreen(nav: nav)))),   // native cart (stage 3)
              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text('Ride', style: FC.t(11, w: FontWeight.w600, c: FC.slate)),
                const SizedBox(height: 8),
              ])),
              _it(Icons.receipt_long_outlined, 'Orders', false, () => nav.page('/my-orders')),
              _it(Icons.person_outline_rounded, 'Account', false, () => nav.page('/account')),
            ]),
          ),
        ),
        Positioned(
          top: -14, left: 0, right: 0,
          child: Center(
            child: GestureDetector(
              onTap: nav.ride,
              child: Container(
                width: 52, height: 52,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Color(0x26101828), blurRadius: 10, offset: Offset(0, 2))]),
                child: const Icon(Icons.directions_car_rounded, color: FC.red, size: 28),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class FoodHeading extends StatelessWidget {
  final String text;
  final VoidCallback? onAll;
  const FoodHeading(this.text, {super.key, this.onAll});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 28, 16, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Text(text, style: FC.t(19, w: FontWeight.w800))),
          if (onAll != null)
            InkWell(onTap: onAll, child: Row(children: [Text('See all', style: FC.t(13, w: FontWeight.w700, c: FC.red)), const Icon(Icons.chevron_right_rounded, color: FC.red, size: 18)])),
        ]),
      );
}

/// Picture with a soft grey box while it loads, and a plain grey box when it cannot load.
class FoodPic extends StatelessWidget {
  final String url;
  final double? w, h;
  final BorderRadius radius;
  final bool grey;
  const FoodPic(this.url, {super.key, this.w, this.h, this.radius = BorderRadius.zero, this.grey = false});
  @override
  Widget build(BuildContext context) {
    Widget box = Container(width: w, height: h, color: const Color(0xFFEEF0F2));
    if (url.isEmpty) return ClipRRect(borderRadius: radius, child: box);
    Widget img = Image(image: FoodApi.image(url), width: w, height: h, fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => box, frameBuilder: (_, child, frame, sync) => sync || frame != null ? child : box);
    if (grey) img = ColorFiltered(colorFilter: const ColorFilter.matrix([0.33, 0.33, 0.33, 0, 0, 0.33, 0.33, 0.33, 0, 0, 0.33, 0.33, 0.33, 0, 0, 0, 0, 0, 1, 0]), child: img);
    return ClipRRect(borderRadius: radius, child: img);
  }
}

/// Big restaurant card (Explore restaurants nearby, lists): cover, closed overlay, name, minutes and cuisines.
class RestaurantCard extends StatelessWidget {
  final Map<String, dynamic> r;
  final VoidCallback onTap;
  final double? width;
  final double imgH;
  final bool rating;
  final String closedText;
  const RestaurantCard(this.r, {super.key, required this.onTap, this.width, this.imgH = 160, this.rating = false, this.closedText = 'Closed Now'});
  @override
  Widget build(BuildContext context) {
    final open = R.open(r), rt = R.rating(r);
    final sub = [R.minutes(r), R.cuisines(r)].where((s) => s.isNotEmpty).join(' · ');
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0x1F111827))),
            child: Stack(alignment: Alignment.center, children: [
              FoodPic(R.cover(r), w: width ?? double.infinity, h: imgH, radius: BorderRadius.circular(13), grey: !open),
              if (!open) Positioned.fill(child: ClipRRect(borderRadius: BorderRadius.circular(13), child: Container(color: const Color(0x73111827)))),
              if (!open)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99)),
                  child: Text(closedText, style: FC.t(13, w: FontWeight.w800)),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text(R.name(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(16, w: FontWeight.w700))),
            if (rating && rt > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: const Color(0x4DF8C63D), borderRadius: BorderRadius.circular(99)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.star_rounded, size: 15, color: Color(0xFF4A0010)),
                  const SizedBox(width: 2),
                  Text(rt.toStringAsFixed(1), style: FC.t(12.5, w: FontWeight.w800, c: const Color(0xFF4A0010))),
                ]),
              ),
          ]),
          if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(14, c: FC.grey)),
        ]),
      ),
    );
  }
}

class FoodLoading extends StatelessWidget {
  const FoodLoading({super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(40),
        child: Center(child: Text('Loading…', style: FC.t(15, c: const Color(0xFF4B5563)))),
      );
}

class FoodMessage extends StatelessWidget {
  final String text;
  final VoidCallback? retry;
  const FoodMessage(this.text, {super.key, this.retry});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(children: [
          Text(text, textAlign: TextAlign.center, style: FC.t(14.5, c: const Color(0xFF4B5563))),
          if (retry != null) ...[
            const SizedBox(height: 12),
            TextButton(onPressed: retry, child: Text('Try Again', style: FC.t(14.5, w: FontWeight.w700, c: FC.red))),
          ],
        ]),
      );
}

/// The ≡ menu, the same items as zarrasha.store: Home, Categories, Restaurants, Cuisines, Terms & Conditions, Privacy Policy,
/// Theme Mode, Language, and Sign In / Sign Up when signed out.
class FoodDrawer extends StatefulWidget {
  final FoodNav nav;
  final List<Map<String, dynamic>> cats, cuisines;
  final void Function(String title, Future<List<Map<String, dynamic>>> Function() load) openList;
  final void Function(String kind) openGrid;
  final void Function(int id, String name) openCategory;
  const FoodDrawer({super.key, required this.nav, required this.cats, required this.cuisines, required this.openList, required this.openGrid, required this.openCategory});
  @override
  State<FoodDrawer> createState() => _FoodDrawerState();
}

class _FoodDrawerState extends State<FoodDrawer> {
  String open = '';
  static const ink = Color(0xFF121828);

  Widget _row(String label, {VoidCallback? onTap, Widget? trail, bool expand = false}) => InkWell(
        onTap: expand ? () => setState(() => open = open == label ? '' : label) : onTap,
        child: Container(
          height: 50, padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(color: expand && open == label ? FC.red : null, border: const Border(bottom: BorderSide(color: Color(0xFFF1F2F4)))),
          child: Row(children: [
            Expanded(child: Text(label, style: FC.t(13, c: expand && open == label ? Colors.white : ink))),
            if (expand) Icon(open == label ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, size: 20, color: open == label ? Colors.white : ink),
            if (trail != null) trail,
          ]),
        ),
      );

  Widget _all(VoidCallback f) => InkWell(
        onTap: () { Navigator.of(context).pop(); f(); },
        child: Container(alignment: Alignment.center, height: 40,
            child: Text('View all', style: FC.t(12, c: FC.red).copyWith(decoration: TextDecoration.underline, decorationColor: FC.red))),
      );

  Widget _sub(List<Map<String, dynamic>> items, Future<List<Map<String, dynamic>>> Function(int id) load, {bool cat = false}) => Column(
        children: items.map((c) {
          final id = int.tryParse('${c['id']}') ?? 0, name = '${c['name'] ?? ''}'.trim();
          return InkWell(
            onTap: () { Navigator.of(context).pop(); if (cat) { widget.openCategory(id, name); } else { widget.openList('Cuisine Restaurant', () => load(id)); } },
            child: Container(alignment: Alignment.centerLeft, height: 40, padding: const EdgeInsets.only(left: 28, right: 16),
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(12, c: ink))),
          );
        }).toList(),
      );

  @override
  Widget build(BuildContext context) {
    final nav = widget.nav;
    // the website menu opens under the red top and stops above the bottom bar
    final topH = MediaQuery.of(context).padding.top + 48;
    return Drawer(
      width: 265, backgroundColor: Colors.transparent, elevation: 0, shape: const RoundedRectangleBorder(),
      child: Padding(
        padding: EdgeInsets.only(top: topH, bottom: 72 + MediaQuery.of(context).padding.bottom),
        child: Container(color: Colors.white, child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.only(top: 8), children: [
              _row('Home', onTap: () { Navigator.of(context).pop(); Navigator.of(context).popUntil((r) => r.isFirst || r.settings.name == 'foodHome'); }),
              _row('Categories', expand: true),
              if (open == 'Categories') ...[_sub(widget.cats.take(10).toList(), (id) async => <Map<String, dynamic>>[], cat: true), _all(() => widget.openGrid('category'))],
              _row('Restaurants', expand: true),
              if (open == 'Restaurants') _all(() => widget.openList('Restaurants', FoodApi.allRestaurants)),
              _row('Cuisines', expand: true),
              if (open == 'Cuisines') ...[_sub(widget.cuisines.take(10).toList(), FoodApi.byCuisine), _all(() => widget.openGrid('cuisine'))],
              _row('Terms & Conditions', onTap: () => nav.page('/terms-and-conditions')),
              _row('Privacy Policy', onTap: () => nav.page('/privacy-policy')),
              _row('Theme Mode', onTap: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Dark Mode Is Coming to the App Soon.'))),
                  trail: Container(width: 40, height: 22, decoration: BoxDecoration(color: FC.red, borderRadius: BorderRadius.circular(11)), alignment: Alignment.centerRight,
                      padding: const EdgeInsets.all(2), child: Container(width: 18, height: 18, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                          child: const Icon(Icons.light_mode_rounded, size: 13, color: FC.red)))),
              _row('Language', onTap: () {}, trail: Row(children: [const Text('🇺🇸', style: TextStyle(fontSize: 15)), const SizedBox(width: 6), Text('En', style: FC.t(14, c: ink)), const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: ink)])),
            ]),
          ),
          if (!nav.signedIn)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(children: [
                SizedBox(
                  width: double.infinity, height: 40,
                  child: FilledButton.icon(onPressed: () => nav.page('/account'), icon: const Icon(Icons.lock_rounded, size: 18, color: Colors.white),
                      style: FilledButton.styleFrom(backgroundColor: FC.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
                      label: Text('Sign In', style: FC.t(15, w: FontWeight.w600, c: Colors.white))),
                ),
              ]),
            ),
        ])),
      ),
    );
  }
}

String foodPrice(Map p) {
  final v = double.tryParse('${p['price'] ?? 0}') ?? 0;
  return 'Rs${v.toStringAsFixed(2)}';
}
String foodTime(Map p) {
  final t = '${p['restaurant_delivery_time'] ?? p['delivery_time'] ?? ''}'.replaceAll('-min', '').trim();
  return t.isEmpty ? '' : '$t min';
}

/// Food card, as on zarrasha.store search and category pages: picture with minutes and +, name, price.
Widget foodItemCard(Map<String, dynamic> p, FoodNav nav) => Builder(builder: (context) => _foodItemCard(context, p, nav));
Widget _foodItemCard(BuildContext context, Map<String, dynamic> p, FoodNav nav) {
  // zarrasha.store food card at phone size: 5 inside, picture 142 high (radius 8) with a dark fade, time and + at the bottom right,
  // name up to 2 lines, price at the bottom of the card
  return GestureDetector(
    onTap: () => openRestaurant(context, {'id': p['restaurant_id']}, nav),
    child: Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Color(0x1F101828), blurRadius: 12, offset: Offset(0, 2))]),
      padding: const EdgeInsets.all(5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Stack(children: [
          FoodPic('${p['image_full_url'] ?? ''}', w: double.infinity, h: 142, radius: BorderRadius.circular(8)),
          Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 50, decoration: BoxDecoration(borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black.withValues(alpha: 0.6)])))),
          if (foodTime(p).isNotEmpty) Positioned(right: 44, bottom: 10, child: Text(foodTime(p).replaceAll(RegExp(r'\s*min.*$'), ''), style: FC.t(12, w: FontWeight.w600, c: const Color(0xFFF9FAFC)))),
          Positioned(right: 6, bottom: 6, child: Container(width: 30, height: 30, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
              alignment: Alignment.center, child: Text('+', style: FC.t(24, w: FontWeight.w700, c: FC.red, h: 1)))),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(5, 8, 5, 0),
          child: Text('${p['name'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: FC.t(13, w: FontWeight.w500, c: FC.body, h: 1.3)),
        ),
        const Spacer(),
        Padding(padding: const EdgeInsets.fromLTRB(5, 0, 5, 6), child: Text(foodPrice(p), style: FC.t(13, w: FontWeight.w700, c: FC.red))),
      ]),
    ),
  );
}


/// The green WhatsApp order button at the bottom right, as on zarrasha.store.
class FoodWhatsApp extends StatelessWidget {
  final FoodNav nav;
  const FoodWhatsApp({super.key, required this.nav});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: GestureDetector(
          onTap: () => nav.open('https://wa.me/923340724724'),
          child: Container(
            width: 50, height: 50, padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(color: Color(0xFF25D366), shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: Color(0x38000000), blurRadius: 18, offset: Offset(0, 6))]),
            child: const CustomPaint(painter: _WaMark()),
          ),
        ),
      );
}

/// The WhatsApp mark (speech bubble with phone), drawn the same as on zarrasha.store (white on green).
class _WaMark extends CustomPainter {
  const _WaMark();
  @override
  void paint(Canvas c, Size s) {
    final k = s.width / 32;
    final p = Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 2.3 * k;
    // bubble with the tail at the bottom left
    final b = Path()
      ..addArc(Rect.fromCircle(center: Offset(16 * k, 15.6 * k), radius: 11.4 * k), 2.25, 5.6);
    c.drawPath(b, p);
    final tail = Path()
      ..moveTo(6.2 * k, 22.4 * k)
      ..lineTo(4.2 * k, 28.2 * k)
      ..lineTo(10.2 * k, 26.2 * k);
    c.drawPath(tail, p..strokeJoin = StrokeJoin.round);
    // phone handset
    final f = Paint()..color = Colors.white..style = PaintingStyle.fill;
    final h = Path()
      ..moveTo(11.6 * k, 10.6 * k)
      ..cubicTo(12.4 * k, 9.6 * k, 13.4 * k, 9.8 * k, 13.8 * k, 10.6 * k)
      ..lineTo(14.8 * k, 12.9 * k)
      ..cubicTo(15.0 * k, 13.5 * k, 14.7 * k, 14.0 * k, 14.2 * k, 14.5 * k)
      ..cubicTo(14.8 * k, 16.2 * k, 16.0 * k, 17.4 * k, 17.6 * k, 18.1 * k)
      ..cubicTo(18.1 * k, 17.6 * k, 18.6 * k, 17.3 * k, 19.2 * k, 17.5 * k)
      ..lineTo(21.4 * k, 18.5 * k)
      ..cubicTo(22.2 * k, 18.9 * k, 22.4 * k, 19.8 * k, 21.4 * k, 20.6 * k)
      ..cubicTo(20.2 * k, 21.8 * k, 18.6 * k, 21.9 * k, 16.4 * k, 20.6 * k)
      ..cubicTo(13.8 * k, 19.1 * k, 12.0 * k, 17.2 * k, 10.8 * k, 14.6 * k)
      ..cubicTo(10.1 * k, 13.0 * k, 10.4 * k, 11.8 * k, 11.6 * k, 10.6 * k)
      ..close();
    c.drawPath(h, f);
  }
  @override
  bool shouldRepaint(covariant CustomPainter o) => false;
}
