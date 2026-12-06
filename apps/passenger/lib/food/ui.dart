// Native food screens: the zarrasha.store look (Rubik, logo red, rounded cards) shared by every food screen.
import 'package:flutter/material.dart';

import 'api.dart';

class FC {
  static const red = Color(0xFFCC021B);
  static const ink = Color(0xFF111827);
  static const grey = Color(0xFF6B7280);
  static const line = Color(0xFFE5E7EB);
  static const pink = Color(0xFFFDECEC);
  static const yellow = Color(0xFFF7C744);
  static const page = Color(0xFFFCFCFC);
  static const font = 'Rubik';
  static TextStyle t(double size, {FontWeight w = FontWeight.w400, Color c = ink, double? h}) =>
      TextStyle(fontFamily: font, fontSize: size, fontWeight: w, color: c, height: h);
}

/// What a food screen asks the app to do outside the native screens (open a web page, open ZarRide).
class FoodNav {
  final void Function(String url) web;
  final VoidCallback ride;
  const FoodNav({required this.web, required this.ride});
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
          Container(
            width: 30, height: 30, margin: const EdgeInsets.only(left: 6, right: 6),
            decoration: BoxDecoration(color: FC.red, borderRadius: BorderRadius.circular(6), border: Border.all(color: Colors.white, width: 1.5)),
            alignment: Alignment.center,
            child: Text('Z', style: FC.t(20, w: FontWeight.w900, c: Colors.white, h: 1)),
          ),
        const SizedBox(width: 18),
        const Icon(Icons.location_on, color: Colors.white, size: 18),
        const SizedBox(width: 6),
        Text(FoodApi.place, style: FC.t(15, w: FontWeight.w600, c: Colors.white)),
        const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white, size: 20),
        const Spacer(),
        IconButton(onPressed: () => nav.page('/account'), icon: const Icon(Icons.menu_rounded, color: Colors.white, size: 26), tooltip: 'Menu'),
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
          height: 42, margin: const EdgeInsets.fromLTRB(16, 4, 16, 0), padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            const Icon(Icons.search_rounded, color: Color(0xFF4B5563), size: 20),
            const SizedBox(width: 10),
            Text('Search restaurants or dishes', style: FC.t(14, c: FC.grey)),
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
              Icon(i, color: on ? FC.red : const Color(0xFF6B7280), size: 22),
              const SizedBox(height: 2),
              Text(l, style: FC.t(11.5, w: FontWeight.w600, c: on ? FC.red : const Color(0xFF6B7280))),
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
              _it(Icons.shopping_cart_outlined, 'Cart', false, () => nav.page('/cart')),
              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text('Ride', style: FC.t(11.5, w: FontWeight.w600, c: const Color(0xFF6B7280))),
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
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 12),
        child: Row(children: [
          Expanded(child: Text(text, style: FC.t(19, w: FontWeight.w800))),
          if (onAll != null)
            InkWell(onTap: onAll, child: Row(children: [Text('See all', style: FC.t(14, w: FontWeight.w600, c: FC.red)), const Icon(Icons.chevron_right_rounded, color: FC.red, size: 20)])),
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
  const RestaurantCard(this.r, {super.key, required this.onTap, this.width, this.imgH = 160, this.rating = false});
  @override
  Widget build(BuildContext context) {
    final open = R.open(r), rt = R.rating(r);
    final sub = [R.minutes(r), R.cuisines(r)].where((s) => s.isNotEmpty).join(' • ');
    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: width,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(alignment: Alignment.center, children: [
            FoodPic(R.cover(r), w: width ?? double.infinity, h: imgH, radius: BorderRadius.circular(12), grey: !open),
            if (!open) Positioned.fill(child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Container(color: const Color(0x55374151)))),
            if (!open)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
                child: Text('Closed Now', style: FC.t(13, w: FontWeight.w700)),
              ),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Text(R.name(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(16, w: FontWeight.w700))),
            if (rating)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(8)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.star_rounded, size: 14, color: Color(0xFF6B1A1A)),
                  const SizedBox(width: 2),
                  Text((rt > 0 ? rt : 5.0).toStringAsFixed(1), style: FC.t(12.5, w: FontWeight.w700, c: const Color(0xFF6B1A1A))),
                ]),
              ),
          ]),
          if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(13.5, c: FC.grey))),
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
