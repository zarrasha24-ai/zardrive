// Native food search, copied from zarrasha.store/search: "Find Your Happiness", the search box, Foods and Restaurants tabs.
import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'lists.dart';
import 'ui.dart';

class FoodSearch extends StatefulWidget {
  final FoodNav nav;
  final String start;
  const FoodSearch({super.key, required this.nav, this.start = ''});
  @override
  State<FoodSearch> createState() => _FoodSearchState();
}

class _FoodSearchState extends State<FoodSearch> {
  late final TextEditingController q = TextEditingController(text: widget.start);
  String tab = 'foods';
  List<Map<String, dynamic>>? foods, rests;
  String? err;
  Timer? wait;
  int seq = 0;

  @override
  void initState() {
    super.initState();
    if (widget.start.trim().length >= 2) _run();
  }

  @override
  void dispose() {
    wait?.cancel();
    q.dispose();
    super.dispose();
  }

  void _typed(String _) {
    wait?.cancel();
    wait = Timer(const Duration(milliseconds: 450), _run);
    setState(() {});
  }

  Future<void> _run() async {
    final s = q.text.trim();
    final my = ++seq;
    if (s.length < 2) { setState(() { foods = null; rests = null; err = null; }); return; }
    setState(() { foods = null; rests = null; err = null; });
    try {
      final r = await Future.wait([FoodApi.searchFoods(s), FoodApi.allRestaurants()]);
      if (!mounted || my != seq) return;
      final low = s.toLowerCase();
      setState(() {
        foods = r[0];
        rests = r[1].where((x) => R.name(x).toLowerCase().contains(low) || R.cuisines(x).toLowerCase().contains(low)).toList();
      });
    } catch (e) {
      if (mounted && my == seq) setState(() => err = '$e');
    }
  }

  String _price(Map p) {
    final v = double.tryParse('${p['price'] ?? 0}') ?? 0;
    return 'Rs${v.toStringAsFixed(2)}';
  }
  String _time(Map p) {
    final t = '${p['restaurant_delivery_time'] ?? p['delivery_time'] ?? ''}'.replaceAll('-min', '').trim();
    return t.isEmpty ? '' : '$t min';
  }

  Widget _food(Map<String, dynamic> p) {
    return GestureDetector(
      onTap: () => widget.nav.page('/restaurant/${p['restaurant_id']}'),
      child: Container(
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12),
            boxShadow: const [BoxShadow(color: Color(0x14101828), blurRadius: 10, offset: Offset(0, 2))]),
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(children: [
            FoodPic('${p['image_full_url'] ?? ''}', w: double.infinity, h: 118, radius: BorderRadius.circular(10)),
            Positioned(left: 0, right: 0, bottom: 0, child: Container(height: 46, decoration: BoxDecoration(borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black.withValues(alpha: 0.55)])))),
            if (_time(p).isNotEmpty) Positioned(left: 8, bottom: 8, child: Text(_time(p), style: FC.t(12, w: FontWeight.w500, c: const Color(0xFFF9FAFC)))),
            Positioned(right: 8, bottom: 8, child: Container(width: 30, height: 30, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                alignment: Alignment.center, child: Text('+', style: FC.t(24, w: FontWeight.w700, c: FC.red, h: 1)))),
          ]),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
            child: Text('${p['name'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(13, w: FontWeight.w500, c: FC.body)),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(4, 14, 4, 4), child: Text(_price(p), style: FC.t(13, w: FontWeight.w700, c: FC.red))),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final busy = q.text.trim().length >= 2 && foods == null && err == null;
    final items = tab == 'foods' ? foods : rests;
    return FoodPage(
      nav: widget.nav,
      child: ListView(padding: EdgeInsets.zero, children: [
        Container(
          color: const Color(0xFFFAE6E8),
          padding: const EdgeInsets.fromLTRB(20, 34, 20, 34),
          child: Column(children: [
            Text('FIND YOUR HAPPINESS', textAlign: TextAlign.center, style: FC.t(28, w: FontWeight.w600, c: FC.title)),
            const SizedBox(height: 14),
            Text('For the love of delicious food.', style: FC.t(14, c: const Color(0xFF9B9B9B))),
            const SizedBox(height: 16),
            Container(
              height: 46, padding: const EdgeInsets.only(left: 12, right: 6),
              decoration: BoxDecoration(color: const Color(0xFFF3F4F5), borderRadius: BorderRadius.circular(10)),
              child: Row(children: [
                const Icon(Icons.search_rounded, color: Color(0xFF4B5563)),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: q, autofocus: widget.start.isEmpty, onChanged: _typed, textInputAction: TextInputAction.search, onSubmitted: (_) => _run(),
                    style: FC.t(15), decoration: InputDecoration(border: InputBorder.none, isDense: true, hintText: 'Search foods and restaurants....', hintStyle: FC.t(15, c: const Color(0xFF6B7280))),
                  ),
                ),
                if (q.text.isNotEmpty)
                  GestureDetector(
                    onTap: () { q.clear(); _typed(''); },
                    child: Container(width: 24, height: 24, decoration: const BoxDecoration(color: Color(0xFF9CA3AF), shape: BoxShape.circle),
                        child: const Icon(Icons.close_rounded, size: 16, color: Colors.white)),
                  ),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 22, 16, 12),
          child: Row(children: [
            for (final t in const [['foods', 'Foods'], ['rests', 'Restaurants']])
              GestureDetector(
                onTap: () => setState(() => tab = t[0]),
                child: Padding(
                  padding: const EdgeInsets.only(right: 24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t[1], style: FC.t(14, c: tab == t[0] ? FC.red : FC.body)),
                    const SizedBox(height: 6),
                    Container(width: 42, height: 4, decoration: BoxDecoration(color: tab == t[0] ? FC.red : Colors.transparent, borderRadius: BorderRadius.circular(2))),
                  ]),
                ),
              ),
          ]),
        ),
        if (err != null) FoodMessage(err!, retry: _run)
        else if (q.text.trim().length < 2) const FoodMessage('Type at least 2 letters, for example "pizza" or "biryani".')
        else if (busy) const FoodLoading()
        else if ((items ?? const []).isEmpty) FoodMessage(tab == 'foods' ? 'No dishes found.' : 'No restaurants found.')
        else if (tab == 'foods')
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GridView.count(
              crossAxisCount: 2, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), mainAxisSpacing: 14, crossAxisSpacing: 14, childAspectRatio: 0.82,
              children: items!.map(_food).toList(),
            ),
          )
        else
          ...items!.map((r) => Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 18), child: RestaurantCard(r, imgH: 150, onTap: () => widget.nav.page('/restaurant/${r['slug'] ?? r['id']}')))),
        const SizedBox(height: 16),
      ]),
    );
  }
}
