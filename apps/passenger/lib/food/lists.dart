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
            if (!open) Positioned.fill(child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Container(color: const Color(0x99000000)))),
            if (!open) Text(R.opensAt(r).toUpperCase(), style: FC.t(15, w: FontWeight.w700, c: Colors.white)),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 12, 6, 4),
            child: Text(R.name(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(14.5, w: FontWeight.w700)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
            child: Text('${r['delivery_time'] ?? ''}', style: FC.t(13.5, c: const Color(0xFF4B5563))),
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
          Padding(padding: const EdgeInsets.fromLTRB(16, 26, 16, 16), child: Text(widget.title, style: FC.t(22, w: FontWeight.w800))),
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

class CircleGridScreen extends StatelessWidget {
  final String title, kind;
  final List<Map<String, dynamic>> items;
  final FoodNav nav;
  const CircleGridScreen({super.key, required this.title, required this.items, required this.nav, required this.kind});

  @override
  Widget build(BuildContext context) {
    return FoodPage(
      nav: nav,
      child: ListView(padding: EdgeInsets.zero, children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 26, 16, 16), child: Text(title, style: FC.t(22, w: FontWeight.w800))),
        if (items.isEmpty) const FoodMessage('Nothing to show yet.'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Wrap(
            children: items.map((c) {
              final id = int.tryParse('${c['id']}') ?? 0;
              final img = '${c['image_full_url'] ?? ''}';
              final name = '${c['name'] ?? ''}'.trim();
              return GestureDetector(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RestaurantListScreen(
                    title: name, nav: nav, load: () => kind == 'cuisine' ? FoodApi.byCuisine(id) : FoodApi.byCategory(id)))),
                child: SizedBox(
                  width: (MediaQuery.of(context).size.width - 16) / 3,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Column(children: [
                      img.isEmpty || img.endsWith('def.png')
                          ? Container(width: 76, height: 76, decoration: const BoxDecoration(color: FC.pink, shape: BoxShape.circle), alignment: Alignment.center,
                              child: Text(name.isEmpty ? '' : name[0].toUpperCase(), style: FC.t(24, w: FontWeight.w800, c: FC.red)))
                          : FoodPic(img, w: 76, h: 76, radius: BorderRadius.circular(76)),
                      const SizedBox(height: 8),
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(name, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: FC.t(13.5, w: FontWeight.w600))),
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
