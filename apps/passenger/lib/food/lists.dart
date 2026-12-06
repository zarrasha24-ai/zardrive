// Native food lists: restaurants (all, popular, by cuisine, by category) and the Cuisines / Categories grids.
import 'package:flutter/material.dart';

import 'api.dart';
import 'ui.dart';

/// Red top with Back, then the page title and the restaurant cards (zarrasha.store "Cuisine Restaurant" layout).
class FoodPage extends StatelessWidget {
  final FoodNav nav;
  final Widget child;
  const FoodPage({super.key, required this.nav, required this.child});
  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: FC.page,
        endDrawer: FoodDrawer(nav: nav, cats: FoodApi.lastCats, cuisines: FoodApi.lastCuisines,
            openList: (t, l) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RestaurantListScreen(title: t, load: l, nav: nav))),
            openGrid: (k) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CircleGridScreen(title: k == 'cuisine' ? 'Cuisines' : 'Choose Your Favourite Category',
                items: k == 'cuisine' ? FoodApi.lastCuisines : FoodApi.lastCats, nav: nav, kind: k)))),
        body: Column(children: [
          Container(color: FC.red, padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top), child: FoodTopBar(back: true, nav: nav)),
          Expanded(child: child),
        ]),
        bottomNavigationBar: SafeArea(top: false, child: FoodBottomBar(nav: nav, homeOn: false)),
      );
}

class RestaurantListScreen extends StatefulWidget {
  final String title;
  final Future<List<Map<String, dynamic>>> Function() load;
  final FoodNav nav;
  const RestaurantListScreen({super.key, required this.title, required this.load, required this.nav});
  @override
  State<RestaurantListScreen> createState() => _RestaurantListScreenState();
}

class _RestaurantListScreenState extends State<RestaurantListScreen> {
  List<Map<String, dynamic>>? list;
  String? err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { list = null; err = null; });
    try {
      final l = await widget.load();
      if (mounted) setState(() => list = l);
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
  }

  Widget _card(Map<String, dynamic> r) {
    final open = R.open(r);
    return GestureDetector(
      onTap: () => widget.nav.page('/restaurant/${r['slug'] ?? r['id']}'),
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14),
            boxShadow: const [BoxShadow(color: Color(0x14101828), blurRadius: 10, offset: Offset(0, 2))]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(alignment: Alignment.center, children: [
            FoodPic(R.cover(r), w: double.infinity, h: 130, radius: BorderRadius.circular(10)),
            if (!open) Positioned.fill(child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Container(color: const Color(0x80000000)))),
            if (!open) Text(R.opensAt(r).toUpperCase(), style: FC.t(16, w: FontWeight.w600, c: const Color(0xFFF9FAFC))),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
            child: FractionallySizedBox(widthFactor: 0.5, alignment: Alignment.centerLeft,
                child: Text(R.name(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(12, w: FontWeight.w600, c: const Color(0xFF121828)))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
            child: Text('${r['delivery_time'] ?? ''}', style: FC.t(12, c: const Color(0xFF4B5864))),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = list;
    return FoodPage(
      nav: widget.nav,
      child: RefreshIndicator(
        color: FC.red,
        onRefresh: () async { FoodApi.clearCache(); await _load(); },
        child: ListView(padding: EdgeInsets.zero, children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 26, 16, 16), child: Text(widget.title, style: FC.t(20, w: FontWeight.w700, c: FC.title))),
          if (err != null) FoodMessage(err!, retry: _load)
          else if (l == null) const FoodLoading()
          else if (l.isEmpty) const FoodMessage('No restaurants here yet.')
          else ...l.map(_card),
          const SizedBox(height: 16),
        ]),
      ),
    );
  }
}

class CircleGridScreen extends StatefulWidget {
  final String title, kind;
  final List<Map<String, dynamic>> items;
  final FoodNav nav;
  const CircleGridScreen({super.key, required this.title, required this.items, required this.nav, required this.kind});
  @override
  State<CircleGridScreen> createState() => _CircleGridScreenState();
}

/// zarrasha.store/categories: "Choose Your Favourite Category", a search box and three pictures a row.
class _CircleGridScreenState extends State<CircleGridScreen> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final nav = widget.nav;
    final items = widget.items.where((c) => '${c['name'] ?? ''}'.toLowerCase().contains(q.toLowerCase())).toList();
    final cw = (MediaQuery.of(context).size.width - 32) / 3;
    return FoodPage(
      nav: nav,
      child: ListView(padding: EdgeInsets.zero, children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 26, 16, 14), child: Text(widget.title, style: FC.t(20, w: FontWeight.w700, c: FC.title))),
        Container(
          height: 44, margin: const EdgeInsets.fromLTRB(16, 0, 16, 18), padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: const Color(0xFFF3F4F5), borderRadius: BorderRadius.circular(10)),
          child: Row(children: [
            const Icon(Icons.search_rounded, color: Color(0xFF6B7280)),
            const SizedBox(width: 8),
            Expanded(child: TextField(onChanged: (v) => setState(() => q = v.trim()), style: FC.t(15),
                decoration: InputDecoration(border: InputBorder.none, isDense: true, hintText: widget.kind == 'cuisine' ? 'Search cuisines ...' : 'Search categories ...', hintStyle: FC.t(15, c: const Color(0xFF6B7280))))),
          ]),
        ),
        if (items.isEmpty) const FoodMessage('Nothing to show yet.'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            children: items.map((c) {
              final id = int.tryParse('${c['id']}') ?? 0;
              final img = '${c['image_full_url'] ?? ''}';
              final name = '${c['name'] ?? ''}'.trim();
              return GestureDetector(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RestaurantListScreen(
                    title: name, nav: nav, load: () => widget.kind == 'cuisine' ? FoodApi.byCuisine(id) : FoodApi.byCategory(id)))),
                child: SizedBox(
                  width: cw,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 22),
                    child: Column(children: [
                      img.isEmpty || img.endsWith('def.png')
                          ? Container(width: 52, height: 52, decoration: const BoxDecoration(color: Color(0xFFF1F2F4), shape: BoxShape.circle),
                              child: const Icon(Icons.restaurant_rounded, color: Color(0xFFC4C9D0), size: 24))
                          : FoodPic(img, w: 52, h: 52, radius: BorderRadius.circular(52)),
                      const SizedBox(height: 10),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: FC.t(13, c: FC.body))),
                    ]),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ]),
    );
  }
}
