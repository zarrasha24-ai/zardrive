// Native food stage 3 (owner, 11 Dec 2026): the restaurant page.
// Admin switch "Show menu to customers": off = the simple Order Form, on = the menu with food details, add-ons, cart and checkout.
import 'package:flutter/material.dart';

import 'api.dart';
import 'cart.dart';
import 'order_form.dart';
import 'search.dart';
import 'ui.dart';

/// Opens a restaurant natively (restaurant cards, food cards and search all come here).
void openRestaurant(BuildContext context, Map<String, dynamic> r, FoodNav nav) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => RestaurantPage(start: r, nav: nav)));

class RestaurantPage extends StatefulWidget {
  final Map<String, dynamic> start; // a list card's restaurant, or {'id': …} from a food card
  final FoodNav nav;
  final String? mode; // tests set 'menu' or 'form'
  const RestaurantPage({super.key, required this.start, required this.nav, this.mode});
  @override
  State<RestaurantPage> createState() => _RestaurantPageState();
}

class _RestaurantPageState extends State<RestaurantPage> {
  Map<String, dynamic>? r;
  String? mode, err;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => err = null);
    try {
      final id = widget.start['id'] ?? widget.start['restaurant_id'];
      final full = await FoodApi.restaurant(id);
      final rr = {...widget.start, ...full};
      final m = widget.mode ?? await FoodApi.orderMode(int.tryParse('${rr['id']}') ?? 0);
      if (mounted) setState(() { r = rr; mode = m; });
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (r != null && mode == 'form') return OrderFormScreen(restaurant: r!, nav: widget.nav);
    if (r != null && mode == 'menu') return MenuScreen(r: r!, nav: widget.nav);
    return Scaffold(
      backgroundColor: FC.page,
      body: Column(children: [
        Container(color: FC.red, padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top), child: FoodTopBar(back: true, nav: widget.nav)),
        Expanded(child: err != null ? FoodMessage(err!, retry: _load) : const FoodLoading()),
      ]),
    );
  }
}

// ---------------------------------------------------------------- menu

class MenuScreen extends StatefulWidget {
  final Map<String, dynamic> r;
  final FoodNav nav;
  const MenuScreen({super.key, required this.r, required this.nav});
  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  List<MapEntry<String, List<Map<String, dynamic>>>>? groups;
  String? err;
  int on = 0;
  final scroll = ScrollController();
  final Map<int, GlobalKey> heads = {};
  final cart = FoodCart.i;

  @override
  void initState() {
    super.initState();
    cart.addListener(_redraw);
    _load();
  }

  @override
  void dispose() {
    cart.removeListener(_redraw);
    scroll.dispose();
    super.dispose();
  }

  void _redraw() { if (mounted) setState(() {}); }

  Future<void> _load() async {
    setState(() { err = null; groups = null; });
    try {
      final dishes = await FoodApi.menu(int.tryParse('${widget.r['id']}') ?? 0);
      final cats = await FoodApi.allCategories().catchError((_) => <Map<String, dynamic>>[]);
      final names = {for (final c in cats) '${c['id']}': '${c['name']}'};
      final pos = {for (final c in cats) '${c['id']}': int.tryParse('${c['priority'] ?? c['position'] ?? 0}') ?? 0};
      final g = <String, List<Map<String, dynamic>>>{};
      for (final d in dishes.where(isFood)) {
        // the dish's own (deepest) category, as the website groups the menu
        final ids = d['category_ids'] is List ? (d['category_ids'] as List).whereType<Map>().map((x) => '${x['id']}').toList() : <String>[];
        final cid = ids.isNotEmpty ? ids.last : '${d['category_id'] ?? ''}';
        g.putIfAbsent(names[cid] ?? 'Menu', () => []).add(d);
      }
      final l = g.entries.toList()..sort((a, b) => (pos[names.entries.firstWhere((e) => e.value == a.key, orElse: () => const MapEntry('', '')).key] ?? 0)
          .compareTo(pos[names.entries.firstWhere((e) => e.value == b.key, orElse: () => const MapEntry('', '')).key] ?? 0));
      if (mounted) setState(() => groups = l);
    } catch (e) {
      if (mounted) setState(() => err = '$e');
    }
  }

  void _jump(int i) {
    setState(() => on = i);
    final c = heads[i]?.currentContext;
    if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), alignment: 0.02);
  }

  // foodpanda-style header: full-width cover with round white buttons, logo, name, rating, minutes, closed banner
  Widget _round(IconData i, String tip, VoidCallback f) => Material(
        color: Colors.white, shape: const CircleBorder(), elevation: 2,
        child: InkWell(customBorder: const CircleBorder(), onTap: f,
            child: Tooltip(message: tip, child: SizedBox(width: 38, height: 38, child: Icon(i, size: 20, color: FC.ink)))),
      );

  Widget _header() {
    final r = widget.r, open = R.open(r), rt = R.rating(r);
    final reviews = int.tryParse('${r['rating_count'] ?? 0}') ?? 0;
    final top = MediaQuery.of(context).padding.top;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Stack(clipBehavior: Clip.none, children: [
        Container(color: const Color(0xFFEEF0F2), child: FoodPic(R.cover(r), w: double.infinity, h: 190 + top, grey: !open)),
        Positioned(left: 0, right: 0, top: 0, child: Container(height: 80 + top, decoration: const BoxDecoration(gradient: LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x66000000), Color(0x00000000)])))),
        Positioned(left: 12, top: top + 10, child: _round(Icons.arrow_back_rounded, 'Back', () => Navigator.of(context).maybePop())),
        Positioned(right: 12, top: top + 10, child: _round(Icons.search_rounded, 'Search', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FoodSearch(nav: widget.nav))))),
        Positioned(
          left: 16, bottom: -28,
          child: Container(
            width: 64, height: 64, clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [BoxShadow(color: Color(0x26101828), blurRadius: 10, offset: Offset(0, 2))]),
            child: R.logo(r).isNotEmpty ? FoodPic(R.logo(r), w: 64, h: 64, radius: BorderRadius.circular(11))
                : Center(child: Text(R.name(r).isEmpty ? 'R' : R.name(r)[0], style: FC.t(24, w: FontWeight.w800, c: FC.red))),
          ),
        ),
      ]),
      const SizedBox(height: 36),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(R.name(r), style: FC.t(22, w: FontWeight.w800, c: FC.title)),
          const SizedBox(height: 6),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 6, runSpacing: 4, children: [
            if (rt > 0) ...[
              const Icon(Icons.star_rounded, size: 17, color: Color(0xFFF5A623)),
              Text('${rt.toStringAsFixed(1)}${reviews > 0 ? ' ($reviews+)' : ''}', style: FC.t(13.5, w: FontWeight.w700, c: FC.ink)),
              Text('·', style: FC.t(13.5, c: FC.grey)),
            ],
            if (R.cuisines(r).isNotEmpty) Text(R.cuisines(r), style: FC.t(13.5, c: FC.grey)),
          ]),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: FC.line)),
            child: Row(children: [
              const Icon(Icons.delivery_dining_rounded, size: 20, color: FC.red),
              const SizedBox(width: 8),
              Expanded(child: Text('Delivery ${_mins('${r['delivery_time'] ?? ''}')}', style: FC.t(14, w: FontWeight.w600, c: FC.ink))),
              Text('Cash on Delivery', style: FC.t(12.5, c: FC.grey)),
            ]),
          ),
          if (!open)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xFFFFF4F4), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFF4C7CC))),
              child: Row(children: [
                const Icon(Icons.schedule_rounded, size: 18, color: FC.red),
                const SizedBox(width: 8),
                Expanded(child: Text('Closed Now · ${R.opensAt(r)}. You can look at the menu.', style: FC.t(13.5, w: FontWeight.w600, c: const Color(0xFF8F1B00)))),
              ]),
            ),
        ]),
      ),
    ]);
  }

  /// "Popular" row of dishes with pictures, as on foodpanda.
  Widget _popular(List<Map<String, dynamic>> all) {
    final l = all.where((d) => '${d['image_full_url'] ?? ''}'.isNotEmpty).take(8).toList();
    if (l.length < 3) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 10), child: Row(children: [
        const Icon(Icons.local_fire_department_rounded, color: FC.red, size: 20),
        const SizedBox(width: 6),
        Text('Popular', style: FC.t(18, w: FontWeight.w800, c: FC.title)),
      ])),
      SizedBox(
        height: 196,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: l.length,
          separatorBuilder: (_, __) => const SizedBox(width: 12),
          itemBuilder: (_, i) {
            final d = l[i];
            final (price, from) = menuPrice(d);
            return GestureDetector(
              onTap: () => _openDish(d),
              child: SizedBox(width: 140, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Stack(children: [
                  FoodPic('${d['image_full_url']}', w: 140, h: 120, radius: BorderRadius.circular(12)),
                  Positioned(right: 6, bottom: 6, child: _plus()),
                ]),
                const SizedBox(height: 6),
                Text('${d['name'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: FC.t(13.5, w: FontWeight.w600, c: FC.ink, h: 1.3)),
                const SizedBox(height: 2),
                Text(price > 0 ? '${from ? 'From ' : ''}${rs(price)}' : 'Price on Bill', style: FC.t(13, w: FontWeight.w700, c: FC.ink)),
              ])),
            );
          },
        ),
      ),
      const Divider(height: 28, thickness: 8, color: Color(0xFFF2F4F7)),
    ]);
  }

  Widget _plus() => Container(
        width: 32, height: 32, alignment: Alignment.center,
        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x33101828), blurRadius: 6, offset: Offset(0, 1))]),
        child: const Icon(Icons.add_rounded, color: FC.red, size: 22),
      );

  /// "40-50-min" → "40 to 50 Min"
  String _mins(String t) {
    final n = RegExp(r'\d+').allMatches(t).map((m) => m.group(0)).toList();
    return n.isEmpty ? t : n.length == 1 ? '${n[0]} Min' : '${n[0]} to ${n[1]} Min';
  }

  Widget _pill(IconData i, String t, Color c, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(i, size: 15, color: c),
          const SizedBox(width: 4),
          Text(t, style: FC.t(12.5, w: FontWeight.w700, c: c)),
        ]),
      );

  Widget _tabs(List<String> names) => Container(
        decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Color(0xFFEAECF0)))),
        height: 50,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          itemCount: names.length,
          itemBuilder: (_, i) => InkWell(
            onTap: () => _jump(i),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: i == on ? FC.red : Colors.transparent, width: 3))),
              child: Text(names[i], style: FC.t(14.5, w: i == on ? FontWeight.w800 : FontWeight.w500, c: i == on ? FC.red : const Color(0xFF475467))),
            ),
          ),
        ),
      );

  Widget _dish(Map<String, dynamic> d) {
    final (price, from) = menuPrice(d);
    final base = price + num0(d['price']) - dishPrice(d);
    final inCart = cart.lines.where((l) => '${l.dish['id']}' == '${d['id']}').fold<int>(0, (s, l) => s + l.qty);
    final desc = '${d['description'] ?? ''}'.replaceAll(RegExp(r'<[^>]*>'), '').trim();
    final pic = '${d['image_full_url'] ?? ''}';
    return InkWell(
      onTap: () => _openDish(d),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFF2F4F7)))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (inCart > 0) Container(margin: const EdgeInsets.only(right: 6), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: FC.red, borderRadius: BorderRadius.circular(6)), child: Text('$inCart×', style: FC.t(11.5, w: FontWeight.w800, c: Colors.white))),
              Expanded(child: Text('${d['name'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: FC.t(15, w: FontWeight.w700, c: FC.ink, h: 1.3))),
            ]),
            if (desc.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(desc, maxLines: 2, overflow: TextOverflow.ellipsis, style: FC.t(12.5, c: FC.grey, h: 1.4))),
            const SizedBox(height: 8),
            Row(children: [
              Text(price > 0 ? '${from ? 'From ' : ''}${rs(price)}' : 'Price on Bill', style: FC.t(14.5, w: FontWeight.w700, c: FC.red)),
              if (price < base) Padding(padding: const EdgeInsets.only(left: 6),
                  child: Text(rs(base), style: FC.t(12.5, c: FC.grey).copyWith(decoration: TextDecoration.lineThrough))),
            ]),
          ])),
          const SizedBox(width: 12),
          SizedBox(
            width: 104, height: 104,
            child: Stack(clipBehavior: Clip.none, children: [
              pic.isNotEmpty
                  ? FoodPic(pic, w: 104, h: 104, radius: BorderRadius.circular(12))
                  : Container(decoration: BoxDecoration(color: FC.soft, borderRadius: BorderRadius.circular(12)), alignment: Alignment.center,
                      child: const Icon(Icons.restaurant_rounded, color: FC.red, size: 30)),
              Positioned(right: 6, bottom: 6, child: _plus()),
            ]),
          ),
        ]),
      ),
    );
  }

  Future<void> _openDish(Map<String, dynamic> d) async {
    if (!R.open(widget.r)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${R.name(widget.r)} is closed now. ${R.opensAt(widget.r)}.')));
      return;
    }
    await showDishSheet(context, widget.r, d);
  }

  @override
  Widget build(BuildContext context) {
    final g = groups;
    heads.clear();
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        Expanded(
          child: err != null
              ? ListView(padding: EdgeInsets.zero, children: [_header(), FoodMessage(err!, retry: _load)])
              : g == null
                  ? ListView(padding: EdgeInsets.zero, children: [_header(), const FoodLoading()])
                  : CustomScrollView(controller: scroll, slivers: [
                      SliverToBoxAdapter(child: _header()),
                      SliverToBoxAdapter(child: g.isEmpty ? const SizedBox(height: 12) : _popular(g.expand((e) => e.value).toList())),
                      if (g.isEmpty) const SliverToBoxAdapter(child: FoodMessage('This restaurant has no dishes online yet.'))
                      else ...[
                        SliverPersistentHeader(pinned: true, delegate: _Pinned(_tabs(g.map((e) => e.key).toList()))),
                        for (var i = 0; i < g.length; i++) ...[
                          SliverToBoxAdapter(child: Padding(
                            key: heads[i] = GlobalKey(),
                            padding: const EdgeInsets.fromLTRB(16, 22, 16, 2),
                            child: Text(g[i].key, style: FC.t(19, w: FontWeight.w800, c: FC.title)),
                          )),
                          SliverList.list(children: g[i].value.map(_dish).toList()),
                        ],
                      ],
                      const SliverToBoxAdapter(child: SizedBox(height: 90)),
                    ]),
        ),
      ]),
      bottomNavigationBar: cart.isEmpty || '${cart.restaurant?['id']}' != '${widget.r['id']}'
          ? SafeArea(top: false, child: FoodBottomBar(nav: widget.nav, homeOn: false))
          : CartBar(nav: widget.nav),
    );
  }
}

class _Pinned extends SliverPersistentHeaderDelegate {
  final Widget child;
  _Pinned(this.child);
  @override
  double get minExtent => 50;
  @override
  double get maxExtent => 50;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      DecoratedBox(decoration: BoxDecoration(color: Colors.white, boxShadow: overlapsContent || shrinkOffset > 0 ? const [BoxShadow(color: Color(0x14101828), blurRadius: 6, offset: Offset(0, 2))] : null), child: child);
  @override
  bool shouldRebuild(covariant _Pinned old) => true;
}

/// Red "View Cart" bar at the bottom of the menu.
class CartBar extends StatelessWidget {
  final FoodNav nav;
  const CartBar({super.key, required this.nav});
  @override
  Widget build(BuildContext context) {
    final c = FoodCart.i;
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(16, 8, 16, 10 + MediaQuery.of(context).padding.bottom),
      child: SizedBox(height: 54, child: FilledButton(
        style: FilledButton.styleFrom(backgroundColor: FC.red, padding: const EdgeInsets.symmetric(horizontal: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CartScreen(nav: nav))),
        child: Row(children: [
          Container(width: 28, height: 28, alignment: Alignment.center, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
              child: Text('${c.count}', style: FC.t(14, w: FontWeight.w800, c: FC.red))),
          const SizedBox(width: 10),
          Expanded(child: Text('View Cart', style: FC.t(16.5, w: FontWeight.w800, c: Colors.white))),
          Text(rs(c.itemsTotal), style: FC.t(16.5, w: FontWeight.w800, c: Colors.white)),
        ]),
      )),
    );
  }
}

// ---------------------------------------------------------------- food details (sizes and add-ons)

List<Map<String, dynamic>> _groups(Map d) =>
    (d['variations'] is List ? d['variations'] as List : const []).whereType<Map>().where((v) => v['values'] is List).map((v) => Map<String, dynamic>.from(v)).toList();
List<Map<String, dynamic>> _addOns(Map d) => (d['add_ons'] is List ? d['add_ons'] as List : const []).whereType<Map>().map((v) => Map<String, dynamic>.from(v)).toList();

Future<void> showDishSheet(BuildContext context, Map<String, dynamic> r, Map<String, dynamic> d) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => DishSheet(r: r, d: d),
    );

class DishSheet extends StatefulWidget {
  final Map<String, dynamic> r, d;
  final Map<String, Set<int>>? preset; // tests: chosen options
  final Map<int, int>? presetAddOns;
  const DishSheet({super.key, required this.r, required this.d, this.preset, this.presetAddOns});
  @override
  State<DishSheet> createState() => _DishSheetState();
}

class _DishSheetState extends State<DishSheet> {
  late final List<Map<String, dynamic>> groups = _groups(widget.d), addOns = _addOns(widget.d);
  final Map<String, Set<int>> chosen = {};
  final Map<int, int> extra = {};
  int qty = 1;
  String? warn;

  @override
  void initState() {
    super.initState();
    for (final g in groups) {
      chosen['${g['name']}'] = {...?widget.preset?['${g['name']}']};
    }
    extra.addAll(widget.presetAddOns ?? {});
  }

  bool _single(Map g) => '${g['type']}' != 'multi';
  bool _required(Map g) => '${g['required']}' == 'on' || '${g['required']}' == '1' || g['required'] == true;
  double _minOpt(Map g) => _values(g).map((v) => num0(v['optionPrice'])).fold<double>(double.infinity, (m, v) => v < m ? v : m).clamp(0, double.infinity).toDouble();
  List<Map> _values(Map g) => (g['values'] as List).whereType<Map>().toList();

  List<CartChoice> get _choices => [
        for (final g in groups)
          for (final i in chosen['${g['name']}'] ?? <int>{}) CartChoice('${g['name']}', '${_values(g)[i]['label']}', num0(_values(g)[i]['optionPrice'])),
      ];
  List<CartAddOn> get _picked => [
        for (final a in addOns)
          if ((extra[int.tryParse('${a['id']}') ?? 0] ?? 0) > 0) CartAddOn(int.tryParse('${a['id']}') ?? 0, '${a['name']}', num0(a['price']), extra[int.tryParse('${a['id']}') ?? 0]!),
      ];
  double get _total => CartLine(widget.d, _choices, _picked, qty).total;

  void _add() {
    for (final g in groups) {
      final n = (chosen['${g['name']}'] ?? {}).length;
      final min = int.tryParse('${g['min'] ?? 0}') ?? 0;
      if (_required(g) && n == 0) { setState(() => warn = 'Please choose ${g['name']}.'); return; }
      if (!_single(g) && min > 0 && n < min) { setState(() => warn = 'Choose at least $min for ${g['name']}.'); return; }
    }
    final c = FoodCart.i;
    void go() {
      c.add(widget.r, CartLine(widget.d, _choices, _picked, qty));
      Navigator.of(context).pop();
    }
    if (!c.sameRestaurant(widget.r)) {
      showDialog(context: context, builder: (dc) => AlertDialog(
        title: Text('Start a New Cart?', style: FC.t(18, w: FontWeight.w800)),
        content: Text('Your cart has food from ${R.name(c.restaurant!)}. One order is from one restaurant, so that cart will be cleared.', style: FC.t(14.5, c: FC.body, h: 1.45)),
        actions: [
          TextButton(onPressed: () => Navigator.of(dc).pop(), child: Text('Keep Cart', style: FC.t(14.5, w: FontWeight.w700, c: FC.grey))),
          TextButton(onPressed: () { Navigator.of(dc).pop(); go(); }, child: Text('Clear and Add', style: FC.t(14.5, w: FontWeight.w700, c: FC.red))),
        ],
      ));
      return;
    }
    go();
  }

  Widget _groupTitle(String t, String sub, bool req) => Container(
        color: const Color(0xFFF9FAFB),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t, style: FC.t(15.5, w: FontWeight.w800, c: FC.title)),
            if (sub.isNotEmpty) Text(sub, style: FC.t(12, c: FC.grey)),
          ])),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: req ? FC.soft : const Color(0xFFF2F4F7), borderRadius: BorderRadius.circular(99)),
            child: Text(req ? 'Required' : 'Optional', style: FC.t(11.5, w: FontWeight.w700, c: req ? FC.red : FC.grey)),
          ),
        ]),
      );

  Widget _option(String label, double price, bool on, bool radio, VoidCallback f) => InkWell(
        onTap: f,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(children: [
            Icon(radio ? (on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded) : (on ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded),
                color: on ? FC.red : const Color(0xFF98A2B3), size: 22),
            const SizedBox(width: 10),
            Expanded(child: Text(label, style: FC.t(15, w: on ? FontWeight.w600 : FontWeight.w400, c: FC.ink))),
            if (price > 0) Text('+ ${rs(price)}', style: FC.t(14, w: FontWeight.w600, c: FC.ink)),
          ]),
        ),
      );

  Widget _step(int v, ValueChanged<int> set, {int min = 0, double size = 34}) => Row(mainAxisSize: MainAxisSize.min, children: [
        _round(Icons.remove_rounded, v > min ? () => set(v - 1) : null, size),
        SizedBox(width: size * 0.95, child: Text('$v', textAlign: TextAlign.center, style: FC.t(size * 0.48, w: FontWeight.w800))),
        _round(Icons.add_rounded, () => set(v + 1), size),
      ]);
  Widget _round(IconData i, VoidCallback? f, double s) => InkWell(
        onTap: f,
        customBorder: const CircleBorder(),
        child: Container(width: s, height: s, alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: f == null ? const Color(0xFFF2F4F7) : FC.soft),
            child: Icon(i, size: s * 0.55, color: f == null ? const Color(0xFF98A2B3) : FC.red)),
      );

  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final pic = '${d['image_full_url'] ?? ''}';
    final desc = '${d['description'] ?? ''}'.replaceAll(RegExp(r'<[^>]*>'), '').trim();
    final (price, from) = menuPrice(d);
    final base = price + num0(d['price']) - dishPrice(d);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(
          child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
            Stack(children: [
              pic.isNotEmpty
                  ? FoodPic(pic, w: double.infinity, h: 200, radius: const BorderRadius.vertical(top: Radius.circular(20)))
                  : const SizedBox(height: 56),
              Positioned(right: 10, top: 10, child: InkWell(
                onTap: () => Navigator.of(context).pop(),
                customBorder: const CircleBorder(),
                child: Container(width: 34, height: 34, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle,
                    boxShadow: [BoxShadow(color: Color(0x33101828), blurRadius: 6)]), child: const Icon(Icons.close_rounded, size: 20, color: FC.ink)),
              )),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${d['name'] ?? ''}', style: FC.t(19, w: FontWeight.w800, c: FC.title)),
                const SizedBox(height: 4),
                Row(children: [
                  Text(price > 0 ? '${from ? 'From ' : ''}${rs(price)}' : 'Price on Bill', style: FC.t(16, w: FontWeight.w800, c: FC.red)),
                  if (price < base) Padding(padding: const EdgeInsets.only(left: 6), child: Text(rs(base), style: FC.t(13, c: FC.grey).copyWith(decoration: TextDecoration.lineThrough))),
                ]),
                if (desc.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(desc, style: FC.t(13.5, c: FC.grey, h: 1.45))),
              ]),
            ),
            for (final g in groups) ...[
              _groupTitle('${g['name']}', _single(g) ? 'Choose 1' : 'Choose any${(int.tryParse('${g['max'] ?? 0}') ?? 0) > 0 ? ' (up to ${g['max']})' : ''}', _required(g)),
              for (var i = 0; i < _values(g).length; i++)
                // a required size is already in the price shown above, so each option shows only what it adds to the cheapest one
                _option('${_values(g)[i]['label']}', num0(_values(g)[i]['optionPrice']) - (_required(g) ? _minOpt(g) : 0), chosen['${g['name']}']!.contains(i), _single(g), () => setState(() {
                  warn = null;
                  final s = chosen['${g['name']}']!;
                  if (_single(g)) { s..clear()..add(i); return; }
                  final max = int.tryParse('${g['max'] ?? 0}') ?? 0;
                  if (s.contains(i)) { s.remove(i); } else if (max == 0 || s.length < max) { s.add(i); }
                })),
            ],
            if (addOns.isNotEmpty) ...[
              _groupTitle('Add-Ons', 'Add as many as you like', false),
              for (final a in addOns)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${a['name']}', style: FC.t(15, c: FC.ink)),
                      Text('+ ${rs(num0(a['price']))}', style: FC.t(13, w: FontWeight.w600, c: FC.grey)),
                    ])),
                    _step(extra[int.tryParse('${a['id']}') ?? 0] ?? 0, (v) => setState(() => extra[int.tryParse('${a['id']}') ?? 0] = v), size: 30),
                  ]),
                ),
            ],
            const SizedBox(height: 8),
          ]),
        ),
        Container(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + MediaQuery.of(context).padding.bottom),
          decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x14101828), blurRadius: 10, offset: Offset(0, -2))]),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (warn != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('⚠ $warn', style: FC.t(13.5, w: FontWeight.w700, c: OF.warn))),
            Row(children: [
              _step(qty, (v) => setState(() => qty = v), min: 1, size: 38),
              const SizedBox(width: 12),
              Expanded(child: SizedBox(height: 52, child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: FC.red, padding: const EdgeInsets.symmetric(horizontal: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                onPressed: _add,
                child: Row(children: [
                  Expanded(child: Text('Add to Cart', style: FC.t(16, w: FontWeight.w800, c: Colors.white))),
                  Text(rs(_total), style: FC.t(16, w: FontWeight.w800, c: Colors.white)),
                ]),
              ))),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- cart

class CartScreen extends StatefulWidget {
  final FoodNav nav;
  const CartScreen({super.key, required this.nav});
  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  final c = FoodCart.i;
  @override
  void initState() { super.initState(); c.addListener(_r); }
  @override
  void dispose() { c.removeListener(_r); super.dispose(); }
  void _r() { if (mounted) setState(() {}); }

  Widget _line(CartLine l) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFF2F4F7)))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          l.picture.isNotEmpty ? FoodPic(l.picture, w: 60, h: 60, radius: BorderRadius.circular(10))
              : Container(width: 60, height: 60, decoration: BoxDecoration(color: FC.soft, borderRadius: BorderRadius.circular(10)), child: const Icon(Icons.restaurant_rounded, color: FC.red)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: FC.t(15, w: FontWeight.w700, c: FC.ink)),
            if (l.details.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(l.details, style: FC.t(12.5, c: FC.grey, h: 1.35))),
            const SizedBox(height: 6),
            Text(rs(l.total), style: FC.t(14.5, w: FontWeight.w800, c: FC.red)),
          ])),
          Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: FC.line)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(visualDensity: VisualDensity.compact, onPressed: () => c.setQty(l, l.qty - 1), tooltip: l.qty == 1 ? 'Remove' : 'Less',
                  icon: Icon(l.qty == 1 ? Icons.delete_outline_rounded : Icons.remove_rounded, size: 18, color: FC.red)),
              Text('${l.qty}', style: FC.t(15, w: FontWeight.w800)),
              IconButton(visualDensity: VisualDensity.compact, onPressed: () => c.setQty(l, l.qty + 1), tooltip: 'More', icon: const Icon(Icons.add_rounded, size: 18, color: FC.red)),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final r = c.restaurant;
    return Scaffold(
      backgroundColor: FC.page,
      body: Column(children: [
        Container(
          color: FC.red,
          padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
          child: SizedBox(height: 50, child: Row(children: [
            IconButton(onPressed: () => Navigator.of(context).maybePop(), tooltip: 'Back', icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 22)),
            Expanded(child: Text('My Cart', style: FC.t(18, w: FontWeight.w800, c: Colors.white))),
            if (!c.isEmpty) TextButton(onPressed: c.clear, child: Text('Clear Cart', style: FC.t(13.5, w: FontWeight.w700, c: Colors.white))),
          ])),
        ),
        Expanded(
          child: c.isEmpty || r == null
              ? Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.shopping_cart_outlined, size: 56, color: Color(0xFFC4C9D0)),
                  const SizedBox(height: 10),
                  Text('Your Cart Is Empty', style: FC.t(18, w: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text('Open a restaurant and tap + on a dish to add it.', textAlign: TextAlign.center, style: FC.t(14, c: FC.grey)),
                  const SizedBox(height: 14),
                  OutlinedButton(onPressed: () => Navigator.of(context).popUntil((x) => x.isFirst || x.settings.name == 'foodHome'),
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: FC.red), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
                      child: Text('Browse Restaurants', style: FC.t(14.5, w: FontWeight.w700, c: FC.red))),
                ])))
              : ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 16), children: [
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: OF.line)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        FoodPic(R.logo(r), w: 34, h: 34, radius: BorderRadius.circular(8)),
                        const SizedBox(width: 10),
                        Expanded(child: Text(R.name(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(16, w: FontWeight.w800, c: FC.title))),
                        TextButton(onPressed: () => Navigator.of(context).maybePop(), child: Text('+ Add More', style: FC.t(13.5, w: FontWeight.w700, c: FC.red))),
                      ]),
                      ...c.lines.map(_line),
                    ]),
                  ),
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: OF.line)),
                    child: Column(children: [
                      _sum('Items (${c.count})', rs(c.itemsTotal)),
                      _sum('Delivery Charge', 'At Checkout', muted: true),
                      const Divider(height: 18, color: OF.line),
                      _sum('Food Bill', rs(c.itemsTotal), bold: true),
                    ]),
                  ),
                ]),
        ),
      ]),
      bottomNavigationBar: c.isEmpty ? null : Container(
        color: Colors.white,
        padding: EdgeInsets.fromLTRB(16, 8, 16, 10 + MediaQuery.of(context).padding.bottom),
        child: SizedBox(height: 54, child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: FC.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CheckoutScreen(nav: widget.nav))),
          child: Text('Go to Checkout', style: FC.t(17, w: FontWeight.w800, c: Colors.white)),
        )),
      ),
    );
  }
}

Widget _sum(String a, String b, {bool bold = false, bool muted = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Text(a, style: FC.t(bold ? 16 : 14.5, w: bold ? FontWeight.w800 : FontWeight.w400, c: FC.ink)),
        const Spacer(),
        Text(b, style: FC.t(bold ? 16 : 14.5, w: bold ? FontWeight.w800 : FontWeight.w600, c: muted ? FC.grey : FC.ink)),
      ]),
    );

// ---------------------------------------------------------------- checkout

/// Checkout for menu restaurants. The order goes to the Service Support Agent like the Order Form (Cash on Delivery),
/// with the cart written out line by line, so the rider buys exactly these dishes.
class CheckoutScreen extends StatefulWidget {
  final FoodNav nav;
  const CheckoutScreen({super.key, required this.nav});
  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final c = FoodCart.i;
  final name = TextEditingController(), phone = TextEditingController(), note = TextEditingController();
  final to = DeliverTo();
  Map<String, dynamic>? quote, done;
  bool quoting = false, busy = false, missAddr = false;
  String? error;
  String acctName = '', acctPhone = '';

  @override
  void initState() {
    super.initState();
    to.addListener(_moved);
    _load();
  }

  @override
  void dispose() {
    to.dispose();
    for (final x in [name, phone, note]) { x.dispose(); }
    super.dispose();
  }

  String? _at;
  void _moved() {
    final w = '${to.pick}|${to.here}';
    if (to.dest != null && w != _at) { _at = w; _quote(); }
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (!FoodApi.signedIn && FoodApi.override == null) return;
    try {
      final l = await FoodApi.addresses();
      final u = await FoodApi.customer();
      if (!mounted) return;
      acctName = [u['f_name'], u['l_name']].where((x) => x != null && '$x'.trim().isNotEmpty).join(' ').trim();
      acctPhone = '${u['phone'] ?? ''}'.trim();
      name.text = acctName; phone.text = acctPhone;
      to.saved = l;
      if (l.isNotEmpty) to.choose(l.first['id']);
    } catch (_) {}
  }

  Map<String, dynamic>? get dest => to.dest;

  Future<void> _quote() async {
    final d = dest;
    if (d == null) return;
    setState(() => quoting = true);
    final q = await FoodApi.quote(c.restaurantId, num0(d['latitude']), num0(d['longitude']));
    if (mounted) setState(() { quote = q; quoting = false; });
  }

  String _orderText() => c.lines.map((l) => '${l.qty} × ${l.name}${l.details.isNotEmpty ? ' (${l.details})' : ''} = ${rs(l.total)}').join('\n') +
      '\nFood Bill (menu prices): ${rs(c.itemsTotal)}';

  Future<void> _place() async {
    setState(() { error = null; missAddr = dest == null; });
    if (dest == null) { setState(() => error = 'Please choose where to deliver.'); return; }
    if (!FoodApi.signedIn) { widget.nav.page('/account'); return; }
    if (phone.text.replaceAll(RegExp(r'[^0-9]'), '').length < 10) { setState(() => error = 'Add a mobile number the rider can call, e.g. 0300 1234567.'); return; }
    final d = dest!;
    setState(() => busy = true);
    try {
      final nm = name.text.trim(), ph = phone.text.trim();
      final other = nm != acctName || ph != acctPhone;
      final n = [if (other) 'Contact for this order: ${[nm, ph].where((x) => x.isNotEmpty).join(', ')}', note.text.trim()].where((x) => x.isNotEmpty).join(' | ');
      final txt = _orderText();
      final j = await FoodApi.post('/zr/request', {
        'restaurant_id': '${c.restaurantId}', 'request_type': 'agent_orders', 'details': txt.length > 1000 ? txt.substring(0, 1000) : txt, 'rest_ref': '',
        'address': addressText(d), 'latitude': '${d['latitude']}', 'longitude': '${d['longitude']}',
        if (nm.isNotEmpty) 'contact_name': nm, if (ph.isNotEmpty) 'contact_phone': ph,
        'note': n.length > 300 ? n.substring(0, 300) : n, 'request_key': DateTime.now().microsecondsSinceEpoch.toRadixString(16), 'source': 'app',
      });
      if (!mounted) return;
      if (j is Map && j['ok'] == true) { setState(() => done = Map<String, dynamic>.from(j)); c.clear(); }
      else { setState(() => error = '${(j is Map ? j['message'] : null) ?? 'Could not place the order. Please try again.'}'); }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = c.restaurant ?? {};
    if (done != null) {
      final oid = '${done!['order_id'] ?? ''}';
      return OrderShell(r: r, title: 'Order Placed', nav: widget.nav, child: Column(children: [
        const SizedBox(height: 18),
        const Icon(Icons.check_circle_rounded, size: 52, color: OF.ok),
        Text(oid.isNotEmpty ? 'Order #$oid Placed' : 'Order Sent', style: FC.t(18, w: FontWeight.w800, c: OF.text)),
        const SizedBox(height: 4),
        Text('Our Service Agent will confirm the delivery charge. You will get a notification.', textAlign: TextAlign.center, style: FC.t(13.5, c: OF.muted)),
        const SizedBox(height: 16),
        SizedBox(width: double.infinity, height: 48, child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: FC.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          onPressed: () => widget.nav.page(oid.isNotEmpty ? '/my-order/$oid' : '/my-orders'),
          child: Text('Track My Order', style: FC.t(16, w: FontWeight.w800, c: Colors.white)),
        )),
      ]));
    }
    final fee = quote != null ? num0(quote!['fee']) : 0;
    return OrderShell(
      r: r,
      title: 'Checkout',
      nav: widget.nav,
      bottom: Container(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        color: Colors.white,
        child: SizedBox(width: double.infinity, height: 54, child: FilledButton(
          style: FilledButton.styleFrom(backgroundColor: FC.red, padding: const EdgeInsets.symmetric(horizontal: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          onPressed: busy ? null : _place,
          child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
              : Row(children: [
                  Expanded(child: Text('Place Order · Cash on Delivery', style: FC.t(16, w: FontWeight.w800, c: Colors.white))),
                  Text(rs(c.itemsTotal + fee), style: FC.t(16, w: FontWeight.w800, c: Colors.white)),
                ]),
        )),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ofLabel('Your Order'),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: OF.line)),
          child: Column(children: [
            for (final l in c.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 30, child: Text('${l.qty}×', style: FC.t(14.5, w: FontWeight.w800, c: FC.red))),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(l.name, style: FC.t(14.5, w: FontWeight.w600, c: OF.text)),
                    if (l.details.isNotEmpty) Text(l.details, style: FC.t(12, c: OF.muted)),
                  ])),
                  Text(rs(l.total), style: FC.t(14.5, w: FontWeight.w600, c: OF.text)),
                ]),
              ),
          ]),
        ),
        if (FoodApi.signedIn || to.saved.isNotEmpty) ...[
          ofLabel('Your Details'),
          Row(children: [
            Expanded(child: TextField(controller: name, style: FC.t(16, c: OF.text), decoration: ofBox('Name'))),
            const SizedBox(width: 6),
            Expanded(child: TextField(controller: phone, keyboardType: TextInputType.phone, style: FC.t(16, c: OF.text), decoration: ofBox('Mobile Number'))),
          ]),
        ],
        AddressPicker(to: to, missing: missAddr, signedIn: FoodApi.signedIn || to.saved.isNotEmpty, onAdd: () => widget.nav.page('/info?page=profile')),
        const SizedBox(height: 10),
        TextField(controller: note, maxLength: 150, style: FC.t(15, c: OF.text), decoration: ofBox('Note for Rider (Optional)').copyWith(counterText: '')),
        ChargeCard(ready: dest != null, busy: quoting, quote: quote, waitText: 'Shows after you choose the address', foodBill: rs(c.itemsTotal)),
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFF9FAFB), borderRadius: BorderRadius.circular(12), border: Border.all(color: OF.line)),
          child: Row(children: [
            const Icon(Icons.payments_outlined, color: OF.ok, size: 24),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Cash on Delivery', style: FC.t(15, w: FontWeight.w800, c: OF.text)),
              Text('Pay the rider the food bill as on the restaurant receipt plus the delivery charge.', style: FC.t(12.5, c: OF.muted, h: 1.4)),
            ])),
            const Icon(Icons.radio_button_checked_rounded, color: FC.red),
          ]),
        ),
        if (error != null)
          Container(
            margin: const EdgeInsets.only(top: 12), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFEF3F2), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFFECDCA))),
            child: Text(error!, style: FC.t(13.5, c: const Color(0xFFB42318))),
          ),
      ]),
    );
  }
}
