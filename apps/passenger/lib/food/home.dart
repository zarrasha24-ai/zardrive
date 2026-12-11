// Native food Home, copied from zarrasha.store/home at phone size (6 Dec 2026): red top with search and the welcome line,
// Quick Order, four shortcuts, Cuisines, What's on Your Mind (categories), offers, Popular Restaurants, Explore Restaurants Nearby.
import 'package:flutter/material.dart';

import 'api.dart';
import 'lists.dart';
import 'search.dart';
import 'restaurant.dart';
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
      FoodApi.lastCuisines = r[0]; FoodApi.lastCats = r[1];
      setState(() { cuisines = r[0]; cats = r[1]; banners = r[2]; popular = r[3]; all = r[4]; busy = false; });
    } catch (e) {
      if (mounted) setState(() { err = '$e'; busy = false; });
    }
  }

  FoodNav get nav => widget.nav;
  static const webWhatsApp = 'https://wa.me/923340724724', webHelp = '/help-and-support';
  final kPopular = GlobalKey(), kAll = GlobalKey();
  void _to(GlobalKey k) { final c = k.currentContext; if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 400), alignment: 0.02); }
  void _grid(String kind) => kind == 'cuisine' ? _cuisines() : _cats();
  void _cats() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CircleGridScreen(title: 'Choose Your Favourite Category', items: cats, nav: nav, kind: 'category')));
  void _cuisines() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CircleGridScreen(title: 'Cuisines', items: cuisines, nav: nav, kind: 'cuisine')));
  void _open(Map r) => openRestaurant(context, Map<String, dynamic>.from(r), nav);
  void _list(String title, Future<List<Map<String, dynamic>>> Function() load) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => RestaurantListScreen(title: title, load: load, nav: nav)));

  List<Map<String, dynamic>> get nearby {
    var l = List<Map<String, dynamic>>.from(all);
    if (filter == 'rating') l = l.where((r) => R.rating(r) >= 4).toList();
    if (filter == 'open') l = l.where(R.open).toList();
    if (filter == 'near') l.sort((a, b) => (double.tryParse('${a['distance']}') ?? 1e9).compareTo(double.tryParse('${b['distance']}') ?? 1e9));
    return l;
  }

  Widget _tile(IconData i, String l, VoidCallback f) => GestureDetector(
        onTap: f,
        child: Padding(
          padding: EdgeInsets.zero,
          // 80 wide + 8 gap on the website; here one 88 box so a long word like "Restaurants" stays on one line
          child: SizedBox(
            width: 88,
            child: Column(children: [
              Container(width: 64, height: 64, decoration: BoxDecoration(color: FC.pink, borderRadius: BorderRadius.circular(18)), child: Icon(i, color: FC.red, size: 32)),
              const SizedBox(height: 6),
              Text(l, maxLines: 2, textAlign: TextAlign.center, style: FC.t(13, w: FontWeight.w600, h: 1.25)),
            ]),
          ),
        ),
      );

  Widget _circle(Map c, VoidCallback f, {double size = 70}) => GestureDetector(
        onTap: f,
        child: Container(
          width: 76, margin: const EdgeInsets.only(right: 12),
          child: Column(children: [
            '${c['image_full_url'] ?? ''}'.isEmpty || '${c['image_full_url']}'.endsWith('def.png')
                ? Container(width: size, height: size, decoration: const BoxDecoration(color: FC.soft, shape: BoxShape.circle), alignment: Alignment.center,
                    child: Text('${c['name'] ?? ' '}'.trim().isEmpty ? '' : '${c['name']}'.trim()[0].toUpperCase(), style: FC.t(26, w: FontWeight.w900, c: FC.red)))
                : FoodPic('${c['image_full_url']}', w: size, h: size, radius: BorderRadius.circular(size)),
            const SizedBox(height: 6),
            Text('${c['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(12.5, w: FontWeight.w600)),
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(color: on ? FC.ink : Colors.white, borderRadius: BorderRadius.circular(99), border: Border.all(color: on ? FC.ink : FC.line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 15, color: on ? Colors.white : FC.ink), const SizedBox(width: 4)],
            Text(label, style: FC.t(13, w: FontWeight.w700, c: on ? Colors.white : FC.ink)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final body = <Widget>[
      // red welcome line under the fixed red top (the top bar and search stay in place, as on zarrasha.store)
      Container(
        color: FC.red,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text("Peshawar's Favourite Food, Delivered to Your Door", style: FC.t(19, w: FontWeight.w800, c: Colors.white, h: 1.25)),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () => _to(kAll),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                      decoration: BoxDecoration(color: FC.yellow, borderRadius: BorderRadius.circular(99)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text('Start Ordering', style: FC.t(13, w: FontWeight.w700, c: const Color(0xFF4A0010))),
                        const SizedBox(width: 4),
                        const Icon(Icons.arrow_forward_rounded, size: 16, color: Color(0xFF4A0010)),
                      ]),
                    ),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              Container(width: 64, height: 64, decoration: const BoxDecoration(color: FC.yellow, shape: BoxShape.circle),
                  child: Transform.flip(flipX: true, child: const Icon(Icons.delivery_dining_rounded, color: FC.red, size: 38))),
            ]),
          ),
        ]),
      ),
      // white sheet
      Transform.translate(
        offset: const Offset(0, -22),
        child: Container(
          decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
          padding: const EdgeInsets.only(top: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _sheet()),
        ),
      ),
    ];
    return Scaffold(
      backgroundColor: Colors.white,
      endDrawer: FoodDrawer(nav: nav, cats: cats, cuisines: cuisines, openList: _list, openGrid: _grid,
          openCategory: (id, name) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CategoryScreen(id: id, name: name, nav: nav)))),
      body: Column(children: [
        Container(
          color: FC.red,
          padding: EdgeInsets.only(top: top),
          child: Column(children: [
            FoodTopBar(back: false, nav: nav),
            FoodSearchBox(onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FoodSearch(nav: nav)))),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            color: FC.red,
            onRefresh: () async { FoodApi.clearCache(); await _load(); },
            child: ListView(padding: EdgeInsets.zero, children: body),
          ),
        ),
      ]),
      floatingActionButton: FoodWhatsApp(nav: nav),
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
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0x1F000000))),
            child: Row(children: [
              Container(width: 30, height: 30, alignment: Alignment.center, decoration: BoxDecoration(color: FC.yellow, borderRadius: BorderRadius.circular(9)),
                  child: const Text('🛵', style: TextStyle(fontSize: 16))),
              const SizedBox(width: 8),
              Text('Quick order', style: FC.t(13.5, w: FontWeight.w700)),
              Expanded(child: Text(' · order from any shop', maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(13.5, c: FC.slate))),
              Text('›', style: FC.t(18, w: FontWeight.w700, c: FC.red)),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 16),
      SizedBox(
        height: 106,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
          _tile(Icons.storefront_rounded, 'Restaurants', () => _to(kAll)),
          _tile(Icons.local_fire_department_rounded, 'Popular', () => _to(kPopular)),
          _tile(Icons.category_rounded, 'Categories', _cats),
          _tile(Icons.ramen_dining_rounded, 'Cuisines', _cuisines),
          _tile(Icons.chat_rounded, 'WhatsApp order', () => nav.open(webWhatsApp)),
          _tile(Icons.help_outline_rounded, 'Help', () => nav.page(webHelp)),
        ]),
      ),
    ];
    if (busy) return w..add(const FoodLoading());
    if (err != null) return w..add(FoodMessage(err!, retry: _load));
    if (cuisines.isNotEmpty) {
      w.add(FoodHeading('Cuisines', onAll: _cuisines));
      w.add(SizedBox(
        height: 100,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16),
            children: cuisines.map((c) => _circle(c, () => _list('Cuisine Restaurant', () => FoodApi.byCuisine(int.tryParse('${c['id']}') ?? 0)))).toList()),
      ));
    }
    if (cats.isNotEmpty) {
      w.add(FoodHeading("What's on your mind?", onAll: _cats));
      w.add(SizedBox(
        height: 100,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16),
            children: cats.map((c) => _circle(c, () => Navigator.of(context).push(MaterialPageRoute(builder: (_) =>
                CategoryScreen(id: int.tryParse('${c['id']}') ?? 0, name: '${c['name'] ?? ''}'.trim(), nav: nav))))).toList()),
      ));
    }
    if (banners.isNotEmpty) {
      final bw = (MediaQuery.of(context).size.width * 0.82).clamp(0.0, 400.0);
      w.add(const SizedBox(height: 24));
      w.add(SizedBox(
        height: bw / 2,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16),
            children: banners.map((b) => Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: GestureDetector(
                    onTap: () { final rid = b['restaurant'] is Map ? b['restaurant'] : null; if (rid != null) _open(rid); },
                    child: FoodPic('${b['image_full_url'] ?? ''}', w: bw, h: bw / 2, radius: BorderRadius.circular(16)),
                  ),
                )).toList()),
      ));
    }
    if (popular.isNotEmpty) {
      w.add(KeyedSubtree(key: kPopular, child: const FoodHeading('Popular restaurants')));
      w.add(SizedBox(
        height: 222,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16),
            children: popular.map((r) => Padding(padding: const EdgeInsets.only(right: 12), child: RestaurantCard(r, width: 290, imgH: 290 * 9 / 16, rating: true, closedText: 'Closed Now', onTap: () => _open(r)))).toList()),
      ));
    }
    if (!nav.signedIn) {
      w.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
        child: GestureDetector(
          onTap: () => nav.page('/account'),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: const Color(0xFFFFF0F1), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFFF9C9CF))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Order faster with your Zarrasha account', style: FC.t(18, w: FontWeight.w800, h: 1.25)),
              const SizedBox(height: 4),
              Text('Save your addresses, reorder favourites and track every order live.', style: FC.t(13, c: FC.grey, h: 1.5)),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 9),
                decoration: BoxDecoration(color: FC.red, borderRadius: BorderRadius.circular(10)),
                child: Text('Sign up or log in', style: FC.t(14, w: FontWeight.w700, c: Colors.white)),
              ),
            ]),
          ),
        ),
      ));
    }
    w.add(KeyedSubtree(key: kAll, child: const FoodHeading('Explore restaurants nearby')));
    w.add(SizedBox(
      height: 30,
      child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
        _chip('rating', 'Ratings 4.0+', icon: Icons.star_rounded),
        _chip('open', 'Open now'),
        _chip('near', 'Nearest'),
      ]),
    ));
    final l = nearby;
    if (l.isEmpty) w.add(const FoodMessage('No restaurants match this filter.'));
    for (final r in l) {
      // website "compact" list: picture 16:7.5 of the full width, 16 between cards
      w.add(Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 0), child: RestaurantCard(r, imgH: (MediaQuery.of(context).size.width - 32) * 7.5 / 16, onTap: () => _open(r))));
    }
    w.add(const SizedBox(height: 24));
    return w;
  }
}
