// Native food Home, copied from zarrasha.store/home at phone size (6 Dec 2026): red top with search and the welcome line,
// Quick Order, four shortcuts, Cuisines, What's on Your Mind (categories), offers, Popular Restaurants, Explore Restaurants Nearby.
import 'package:flutter/material.dart';

import 'api.dart';
import 'lists.dart';
import 'search.dart';
import 'ui.dart';

class FoodHome extends StatefulWidget {
  final FoodNav nav;
  const FoodHome({super.key, required this.nav});
  @override
  State<FoodHome> createState() => _FoodHomeState();
}

class _FoodHomeState extends State<FoodHome> {
  List<Map<String, dynamic>> cuisines = [], cats = [], banners = [], popular = [], all = [];
  String? err;
  bool busy = true;
  String filter = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { busy = true; err = null; });
    try {
      final r = await Future.wait([FoodApi.cuisines(), FoodApi.categories(), FoodApi.banners(), FoodApi.popular(), FoodApi.allRestaurants()]);
      if (!mounted) return;
      setState(() { cuisines = r[0]; cats = r[1]; banners = r[2]; popular = r[3]; all = r[4]; busy = false; });
    } catch (e) {
      if (mounted) setState(() { err = '$e'; busy = false; });
    }
  }

  FoodNav get nav => widget.nav;
  void _open(Map r) => nav.page('/restaurant/${r['slug'] ?? r['id']}');
  void _list(String title, Future<List<Map<String, dynamic>>> Function() load) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => RestaurantListScreen(title: title, load: load, nav: nav)));

  List<Map<String, dynamic>> get nearby {
    var l = List<Map<String, dynamic>>.from(all);
    if (filter == 'rating') l = l.where((r) => R.rating(r) >= 4).toList();
    if (filter == 'open') l = l.where(R.open).toList();
    if (filter == 'near') l.sort((a, b) => (double.tryParse('${a['distance']}') ?? 1e9).compareTo(double.tryParse('${b['distance']}') ?? 1e9));
    return l;
  }

  Widget _tile(IconData i, String l, VoidCallback f) => Expanded(
        child: GestureDetector(
          onTap: f,
          child: Column(children: [
            Container(width: 64, height: 64, decoration: BoxDecoration(color: FC.pink, borderRadius: BorderRadius.circular(16)), child: Icon(i, color: FC.red, size: 30)),
            const SizedBox(height: 8),
            Text(l, style: FC.t(14, w: FontWeight.w700)),
          ]),
        ),
      );

  Widget _circle(Map c, VoidCallback f, {double size = 72}) => GestureDetector(
        onTap: f,
        child: SizedBox(
          width: size + 18,
          child: Column(children: [
            '${c['image_full_url'] ?? ''}'.isEmpty || '${c['image_full_url']}'.endsWith('def.png')
                ? Container(width: size, height: size, decoration: const BoxDecoration(color: FC.pink, shape: BoxShape.circle), alignment: Alignment.center,
                    child: Text('${c['name'] ?? ' '}'.trim().isEmpty ? '' : '${c['name']}'.trim()[0].toUpperCase(), style: FC.t(24, w: FontWeight.w800, c: FC.red)))
                : FoodPic('${c['image_full_url']}', w: size, h: size, radius: BorderRadius.circular(size)),
            const SizedBox(height: 8),
            Text('${c['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(13.5, w: FontWeight.w600)),
          ]),
        ),
      );

  Widget _chip(String key, String label, {IconData? icon}) {
    final on = filter == key;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => setState(() => filter = on ? '' : key),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: on ? FC.ink : Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: on ? FC.ink : FC.line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 16, color: on ? Colors.white : FC.ink), const SizedBox(width: 4)],
            Text(label, style: FC.t(14, w: FontWeight.w600, c: on ? Colors.white : FC.ink)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final body = <Widget>[
      // red top: bar, search, welcome line
      Container(
        color: FC.red,
        padding: EdgeInsets.only(top: top),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FoodTopBar(back: false, nav: nav),
          FoodSearchBox(onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FoodSearch(nav: nav)))),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 36),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text("Peshawar's Favourite Food, Delivered to Your Door", style: FC.t(19, w: FontWeight.w800, c: Colors.white, h: 1.25)),
                  const SizedBox(height: 12),
                  GestureDetector(
                    onTap: () => _list('Restaurants', FoodApi.allRestaurants),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: FC.yellow, borderRadius: BorderRadius.circular(20)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('Start Ordering', style: FC.t(13.5, w: FontWeight.w700)),
                        const SizedBox(width: 4),
                        const Icon(Icons.arrow_forward_rounded, size: 16, color: FC.ink),
                      ]),
                    ),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              Container(width: 64, height: 64, decoration: const BoxDecoration(color: FC.yellow, shape: BoxShape.circle),
                  child: const Icon(Icons.delivery_dining_rounded, color: FC.red, size: 34)),
            ]),
          ),
        ]),
      ),
      // white sheet
      Transform.translate(
        offset: const Offset(0, -18),
        child: Container(
          decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
          padding: const EdgeInsets.only(top: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _sheet()),
        ),
      ),
    ];
    return Scaffold(
      backgroundColor: Colors.white,
      body: RefreshIndicator(
        color: FC.red,
        onRefresh: () async { FoodApi.clearCache(); await _load(); },
        child: ListView(padding: EdgeInsets.zero, children: body),
      ),
      bottomNavigationBar: SafeArea(top: false, child: FoodBottomBar(nav: nav)),
    );
  }

  List<Widget> _sheet() {
    final w = <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GestureDetector(
          onTap: () => nav.page('/quick-order'),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: FC.line)),
            child: Row(children: [
              Container(width: 30, height: 30, decoration: BoxDecoration(color: FC.yellow, borderRadius: BorderRadius.circular(8)),
                  child: const Icon(Icons.moped_rounded, color: FC.red, size: 18)),
              const SizedBox(width: 8),
              Text('Quick order', style: FC.t(14.5, w: FontWeight.w700)),
              Expanded(child: Text(' • order from any shop', maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(14.5, c: FC.grey))),
              const Icon(Icons.chevron_right_rounded, color: FC.red),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 16),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(children: [
          _tile(Icons.storefront_rounded, 'Restaurants', () => _list('Restaurants', FoodApi.allRestaurants)),
          _tile(Icons.local_fire_department_rounded, 'Popular', () => _list('Popular Restaurants', FoodApi.popular)),
          _tile(Icons.category_rounded, 'Categories', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CircleGridScreen(title: 'Categories', items: cats, nav: nav, kind: 'category')))),
          _tile(Icons.ramen_dining_rounded, 'Cuisines', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CircleGridScreen(title: 'Cuisines', items: cuisines, nav: nav, kind: 'cuisine')))),
        ]),
      ),
    ];
    if (busy) return w..add(const FoodLoading());
    if (err != null) return w..add(FoodMessage(err!, retry: _load));
    if (cuisines.isNotEmpty) {
      w.add(FoodHeading('Cuisines'));
      w.add(SizedBox(
        height: 112,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8),
            children: cuisines.map((c) => _circle(c, () => _list('${c['name']}', () => FoodApi.byCuisine(int.tryParse('${c['id']}') ?? 0)))).toList()),
      ));
    }
    if (cats.isNotEmpty) {
      w.add(FoodHeading("What's on your mind?", onAll: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CircleGridScreen(title: 'Categories', items: cats, nav: nav, kind: 'category')))));
      w.add(SizedBox(
        height: 128,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8),
            children: cats.map((c) => _circle(c, () => _list('${c['name']}', () => FoodApi.byCategory(int.tryParse('${c['id']}') ?? 0)), size: 88)).toList()),
      ));
    }
    if (banners.isNotEmpty) {
      w.add(const SizedBox(height: 18));
      w.add(SizedBox(
        height: 190,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16),
            children: banners.map((b) => Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: GestureDetector(
                    onTap: () { final rid = b['restaurant'] is Map ? b['restaurant'] : null; if (rid != null) _open(rid); },
                    child: FoodPic('${b['image_full_url'] ?? ''}', w: 330, h: 190, radius: BorderRadius.circular(14)),
                  ),
                )).toList()),
      ));
    }
    if (popular.isNotEmpty) {
      w.add(FoodHeading('Popular restaurants', onAll: () => _list('Popular Restaurants', FoodApi.popular)));
      w.add(SizedBox(
        height: 236,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16),
            children: popular.map((r) => Padding(padding: const EdgeInsets.only(right: 14), child: RestaurantCard(r, width: 290, imgH: 160, rating: true, onTap: () => _open(r)))).toList()),
      ));
    }
    w.add(FoodHeading('Explore restaurants nearby'));
    w.add(SizedBox(
      height: 40,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
        _chip('rating', 'Ratings 4.0+', icon: Icons.star_rounded),
        _chip('open', 'Open now'),
        _chip('near', 'Nearby'),
      ]),
    ));
    final l = nearby;
    if (l.isEmpty) w.add(const FoodMessage('No restaurants match this filter.'));
    for (final r in l) {
      w.add(Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: RestaurantCard(r, imgH: 160, onTap: () => _open(r))));
    }
    w.add(const SizedBox(height: 24));
    return w;
  }
}
