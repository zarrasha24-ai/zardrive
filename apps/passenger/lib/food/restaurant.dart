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

  Future<void> _jump(int i) async {
    setState(() => on = i);
    final c = heads[i]?.currentContext;
    if (c == null) return;
    _jumping = true;
    final top = MediaQuery.of(context).padding.top;
    await Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
        alignment: 0, curve: Curves.easeOut);
    // leave room for the name bar and the tabs above the section title
    if (scroll.hasClients) scroll.jumpTo((scroll.offset - top - 56 - 50 + 8).clamp(0, scroll.position.maxScrollExtent));
    _jumping = false;
    if (mounted) setState(() => on = i);
  }

  // foodpanda-style header: full-width cover with round white buttons, logo, name, rating, minutes, closed banner
  Widget _round(IconData i, String tip, VoidCallback f) => Material(
        color: Colors.white, shape: const CircleBorder(), elevation: 2,
        child: InkWell(customBorder: const CircleBorder(), onTap: f,
            child: Tooltip(message: tip, child: SizedBox(width: 38, height: 38, child: Icon(i, size: 20, color: FC.ink)))),
      );

  Widget _cover(double h) {
    final r = widget.r;
    return Stack(children: [
      Container(color: const Color(0xFFEEF0F2), child: FoodPic(R.cover(r), w: double.infinity, h: h, grey: !R.open(r))),
      Positioned(left: 0, right: 0, top: 0, child: Container(height: 90, decoration: const BoxDecoration(gradient: LinearGradient(
          begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x55000000), Color(0x00000000)])))),
    ]);
  }

  /// Logo, name, rating and cuisines, delivery box, closed banner (under the cover)
  Widget _info() {
    final r = widget.r, open = R.open(r), rt = R.rating(r);
    final reviews = int.tryParse('${r['rating_count'] ?? 0}') ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 52, height: 52, clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFEAECF0))),
            child: R.logo(r).isNotEmpty ? FoodPic(R.logo(r), w: 52, h: 52, radius: BorderRadius.circular(11))
                : Center(child: Text(R.name(r).isEmpty ? 'R' : R.name(r)[0], style: FC.t(22, w: FontWeight.w800, c: FC.red))),
          ),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(R.name(r), maxLines: 2, overflow: TextOverflow.ellipsis, style: FC.t(21, w: FontWeight.w800, c: FC.title, h: 1.2)),
            const SizedBox(height: 4),
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 5, runSpacing: 2, children: [
              if (rt > 0) ...[
                const Icon(Icons.star_rounded, size: 16, color: Color(0xFFF5A623)),
                Text(rt.toStringAsFixed(1), style: FC.t(13, w: FontWeight.w700, c: FC.ink)),
                if (reviews > 0) Text('($reviews+ Ratings)', style: FC.t(13, c: FC.grey)),
                Text('·', style: FC.t(13, c: FC.grey)),
              ],
              if (R.cuisines(r).isNotEmpty) Text(R.cuisines(r), style: FC.t(13, c: FC.grey)),
            ]),
          ])),
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: FC.line)),
          child: Row(children: [
            const Icon(Icons.delivery_dining_rounded, size: 20, color: FC.ink),
            const SizedBox(width: 8),
            Expanded(child: Text('Delivery ${_mins('${r['delivery_time'] ?? ''}')}', style: FC.t(14, w: FontWeight.w600, c: FC.ink))),
            Text('Cash on Delivery', style: FC.t(12.5, c: FC.grey)),
          ]),
        ),
        if (!open)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFFF9FAFB), borderRadius: BorderRadius.circular(12), border: Border.all(color: FC.line)),
            child: Row(children: [
              const Icon(Icons.schedule_rounded, size: 18, color: FC.red),
              const SizedBox(width: 8),
              Expanded(child: Text('Closed Until ${R.opensAt(r).replaceFirst('Open at ', '')} · You Can Look at the Menu', style: FC.t(13.5, w: FontWeight.w600, c: FC.ink))),
            ]),
          ),
      ]),
    );
  }

  /// Loading and error states: the cover with Back, then the info
  Widget _header() {
    final top = MediaQuery.of(context).padding.top;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Stack(children: [
        _cover(190 + top),
        Positioned(left: 12, top: top + 10, child: _round(Icons.arrow_back_rounded, 'Back', () => Navigator.of(context).maybePop())),
      ]),
      _info(),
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
              Text(price > 0 ? '${from ? 'From ' : ''}${rs(price)}' : 'Price on Bill', style: FC.t(14.5, w: FontWeight.w600, c: FC.ink)),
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

  // the tab follows the section on screen (foodpanda pattern)
  void _follow() {
    if (groups == null || _jumping) return;
    var best = 0;
    for (final e in heads.entries) {
      final c = e.value.currentContext;
      final box = c?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      if (box.localToGlobal(Offset.zero).dy < MediaQuery.of(context).padding.top + 56 + 50 + 30) best = e.key > best ? e.key : best;
    }
    if (best != on) setState(() => on = best);
    final show = scroll.hasClients && scroll.offset > 120;
    if (show != collapsed) setState(() => collapsed = show);
  }

  bool collapsed = false, _jumping = false;
  void _search() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FoodSearch(nav: widget.nav)));

  @override
  Widget build(BuildContext context) {
    final g = groups;
    final r = widget.r;
    final top = MediaQuery.of(context).padding.top;
    if (!scroll.hasListeners) scroll.addListener(_follow);
    return Scaffold(
      backgroundColor: Colors.white,
      body: err != null
          ? ListView(padding: EdgeInsets.zero, children: [_header(), FoodMessage(err!, retry: _load)])
          : g == null
              ? ListView(padding: EdgeInsets.zero, children: [_header(), const FoodLoading()])
              : CustomScrollView(controller: scroll, slivers: [
                  SliverAppBar(
                    pinned: true,
                    expandedHeight: 190,
                    toolbarHeight: 56,
                    backgroundColor: Colors.white,
                    surfaceTintColor: Colors.white,
                    elevation: 0,
                    automaticallyImplyLeading: false,
                    leading: collapsed
                        ? IconButton(onPressed: () => Navigator.of(context).maybePop(), tooltip: 'Back', icon: const Icon(Icons.arrow_back_rounded, color: FC.ink))
                        : Padding(padding: const EdgeInsets.all(9), child: _round(Icons.arrow_back_rounded, 'Back', () => Navigator.of(context).maybePop())),
                    title: collapsed ? Text(R.name(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(17, w: FontWeight.w800, c: FC.title)) : null,
                    titleSpacing: 0,
                    actions: [
                      Padding(padding: const EdgeInsets.only(right: 10), child: collapsed
                          ? IconButton(onPressed: _search, tooltip: 'Search', icon: const Icon(Icons.search_rounded, color: FC.ink))
                          : _round(Icons.search_rounded, 'Search', _search)),
                    ],
                    flexibleSpace: FlexibleSpaceBar(collapseMode: CollapseMode.pin, background: _cover(190 + top)),
                  ),
                  SliverToBoxAdapter(child: _info()),
                  SliverToBoxAdapter(child: g.isEmpty ? const SizedBox(height: 12) : _popular(g.expand((e) => e.value).toList())),
                  if (g.isEmpty) const SliverToBoxAdapter(child: FoodMessage('This restaurant has no dishes online yet.'))
                  else ...[
                    SliverPersistentHeader(pinned: true, delegate: _Pinned(_tabs(g.map((e) => e.key).toList()))),
                    for (var i = 0; i < g.length; i++) ...[
                      SliverToBoxAdapter(child: Padding(
                        key: heads.putIfAbsent(i, () => GlobalKey()),
                        padding: const EdgeInsets.fromLTRB(16, 22, 16, 2),
                        child: Text(g[i].key, style: FC.t(19, w: FontWeight.w800, c: FC.title)),
                      )),
                      SliverList.list(children: g[i].value.map(_dish).toList()),
                    ],
                  ],
                  const SliverToBoxAdapter(child: SizedBox(height: 90)),
                ]),
      bottomNavigationBar: cart.isEmpty || '${cart.restaurant?['id']}' != '${widget.r['id']}'
          ? SafeArea(top: false, child: FoodBottomBar(nav: widget.nav, homeOn: false))
          : CartBar(nav: widget.nav),
    );
  }
}

class _Pinned extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double top;
  _Pinned(this.child, {this.top = 0});
  @override
  double get minExtent => 50 + top;
  @override
  double get maxExtent => 50 + top;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => Container(
        color: Colors.white,
        padding: EdgeInsets.only(top: top),
        child: DecoratedBox(decoration: BoxDecoration(color: Colors.white, boxShadow: overlapsContent || shrinkOffset > 0 ? const [BoxShadow(color: Color(0x14101828), blurRadius: 6, offset: Offset(0, 2))] : null), child: child),
      );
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

/// The dish opens full screen (picture, choices, Special Instructions, quantity and Add to Cart).
Future<void> showDishSheet(BuildContext context, Map<String, dynamic> r, Map<String, dynamic> d) => Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => Scaffold(backgroundColor: Colors.white, body: DishSheet(r: r, d: d, full: true)),
    ));

class DishSheet extends StatefulWidget {
  final Map<String, dynamic> r, d;
  final Map<String, Set<int>>? preset; // tests: chosen options
  final Map<int, int>? presetAddOns;
  final bool full;
  const DishSheet({super.key, required this.r, required this.d, this.preset, this.presetAddOns, this.full = false});
  @override
  State<DishSheet> createState() => _DishSheetState();
}

class _DishSheetState extends State<DishSheet> {
  late final List<Map<String, dynamic>> groups = _groups(widget.d), addOns = _addOns(widget.d);
  final Map<String, Set<int>> chosen = {};
  final Map<int, int> extra = {};
  int qty = 1;
  String? warn;
  final note = TextEditingController();
  @override
  void dispose() { note.dispose(); super.dispose(); }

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
      c.add(widget.r, CartLine(widget.d, _choices, _picked, qty, note: note.text.trim()));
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
            child: Text(req ? '1 Required' : 'Optional', style: FC.t(11.5, w: FontWeight.w700, c: req ? FC.red : FC.grey)),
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
    final topPad = widget.full ? MediaQuery.of(context).padding.top : 0.0;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: widget.full ? double.infinity : MediaQuery.of(context).size.height * 0.9),
      child: Column(mainAxisSize: widget.full ? MainAxisSize.max : MainAxisSize.min, children: [
        Flexible(
          child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: [
            Stack(children: [
              pic.isNotEmpty
                  ? FoodPic(pic, w: double.infinity, h: 240 + topPad, radius: widget.full ? BorderRadius.zero : const BorderRadius.vertical(top: Radius.circular(20)))
                  : SizedBox(height: 60 + topPad),
              Positioned(left: 12, top: 10 + topPad, child: InkWell(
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
                  Text(price > 0 ? '${from ? 'From ' : ''}${rs(price)}' : 'Price on Bill', style: FC.t(16, w: FontWeight.w700, c: FC.ink)),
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
              _groupTitle('Add-Ons', 'Add as Many as You Like', false),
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
            _groupTitle('Special Instructions', 'Tell the restaurant about allergies or how you like it', false),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
              child: TextField(controller: note, maxLength: 120, maxLines: 2, minLines: 2, style: FC.t(15, c: FC.ink),
                  decoration: ofBox('e.g. less spicy, no onion')),
            ),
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

/// White top bar for the cart and checkout (clean, as in the big food apps): back, title, small grey line under it.
class WhiteBar extends StatelessWidget implements PreferredSizeWidget {
  final String title, sub;
  final List<Widget> actions;
  const WhiteBar(this.title, {super.key, this.sub = '', this.actions = const []});
  @override
  Size get preferredSize => const Size.fromHeight(60);
  @override
  Widget build(BuildContext context) => AppBar(
        backgroundColor: Colors.white, surfaceTintColor: Colors.white, elevation: 0, scrolledUnderElevation: 1, toolbarHeight: 60,
        leading: IconButton(onPressed: () => Navigator.of(context).maybePop(), tooltip: 'Back', icon: const Icon(Icons.arrow_back_rounded, color: FC.ink)),
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: FC.t(18, w: FontWeight.w800, c: FC.title)),
          if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(12.5, c: FC.grey)),
        ]),
        actions: actions,
        bottom: const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider(height: 1, color: Color(0xFFEAECF0))),
      );
}

Widget _section(String title, Widget child, {Widget? right, IconData? icon}) => Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      color: Colors.white,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (icon != null) ...[Icon(icon, size: 20, color: FC.ink), const SizedBox(width: 8)],
          Expanded(child: Text(title, style: FC.t(16.5, w: FontWeight.w800, c: FC.title))),
          if (right != null) right,
        ]),
        const SizedBox(height: 10),
        child,
      ]),
    );

Widget _stepper(int q, VoidCallback less, VoidCallback more) => Container(
      height: 36,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFFD0D5DD))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero, onPressed: less, tooltip: q == 1 ? 'Remove' : 'Less',
            icon: Icon(q == 1 ? Icons.delete_outline_rounded : Icons.remove_rounded, size: 18, color: FC.ink)),
        SizedBox(width: 18, child: Text('$q', textAlign: TextAlign.center, style: FC.t(15, w: FontWeight.w700))),
        IconButton(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero, onPressed: more, tooltip: 'More', icon: const Icon(Icons.add_rounded, size: 18, color: FC.red)),
      ]),
    );

Widget _bigButton(String text, String right, VoidCallback? onTap, {bool busy = false}) => SizedBox(
      width: double.infinity, height: 52,
      child: FilledButton(
        style: FilledButton.styleFrom(backgroundColor: FC.red, disabledBackgroundColor: const Color(0xFFE4E7EC), padding: const EdgeInsets.symmetric(horizontal: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        onPressed: onTap,
        child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
            : Row(children: [
                Expanded(child: Text(text, style: FC.t(16, w: FontWeight.w700, c: Colors.white))),
                if (right.isNotEmpty) Text(right, style: FC.t(16, w: FontWeight.w700, c: Colors.white)),
              ]),
      ),
    );

class CartScreen extends StatefulWidget {
  final FoodNav nav;
  const CartScreen({super.key, required this.nav});
  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  final c = FoodCart.i;
  List<Map<String, dynamic>> more = [];
  @override
  void initState() { super.initState(); c.addListener(_r); _more(); }
  @override
  void dispose() { c.removeListener(_r); super.dispose(); }
  void _r() { if (mounted) setState(() {}); }

  /// "Popular With Your Order": other dishes of this restaurant with pictures, not in the cart yet
  Future<void> _more() async {
    if (c.restaurant == null) return;
    try {
      final l = await FoodApi.menu(c.restaurantId);
      final inCart = c.lines.map((x) => '${x.dish['id']}').toSet();
      if (mounted) setState(() => more = l.where(isFood).where((d) => !inCart.contains('${d['id']}') && '${d['image_full_url'] ?? ''}'.isNotEmpty).take(8).toList());
    } catch (_) {}
  }

  Widget _line(CartLine l) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          l.picture.isNotEmpty ? FoodPic(l.picture, w: 64, h: 64, radius: BorderRadius.circular(10))
              : Container(width: 64, height: 64, decoration: BoxDecoration(color: const Color(0xFFF2F4F7), borderRadius: BorderRadius.circular(10)),
                  child: const Icon(Icons.restaurant_rounded, color: Color(0xFF98A2B3))),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: FC.t(15, w: FontWeight.w600, c: FC.ink)),
            if (l.details.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(l.details, style: FC.t(12.5, c: FC.grey, h: 1.35))),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Text(rs(l.total), style: FC.t(15, w: FontWeight.w700, c: FC.ink))),
              _stepper(l.qty, () => c.setQty(l, l.qty - 1), () => c.setQty(l, l.qty + 1)),
            ]),
          ])),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final r = c.restaurant;
    if (c.isEmpty || r == null) {
      return Scaffold(
        backgroundColor: Colors.white,
        appBar: const WhiteBar('Cart'),
        body: Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 96, height: 96, decoration: const BoxDecoration(color: Color(0xFFF2F4F7), shape: BoxShape.circle),
              child: const Icon(Icons.shopping_bag_outlined, size: 44, color: Color(0xFF98A2B3))),
          const SizedBox(height: 16),
          Text('Hungry?', style: FC.t(20, w: FontWeight.w800, c: FC.title)),
          const SizedBox(height: 4),
          Text("You haven't added anything to your cart.", textAlign: TextAlign.center, style: FC.t(14.5, c: FC.grey)),
          const SizedBox(height: 18),
          SizedBox(width: 220, height: 46, child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: FC.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            onPressed: () => Navigator.of(context).popUntil((x) => x.isFirst || x.settings.name == 'foodHome'),
            child: Text('Browse Restaurants', style: FC.t(15, w: FontWeight.w700, c: Colors.white)),
          )),
        ]))),
      );
    }
    return Scaffold(
      backgroundColor: const Color(0xFFF2F4F7),
      appBar: WhiteBar('Cart', sub: R.name(r)),
      body: ListView(padding: const EdgeInsets.only(top: 10), children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
          child: Column(children: [
            ...c.lines.map(_line),
            const Divider(height: 1, color: Color(0xFFEAECF0)),
            InkWell(
              onTap: () => Navigator.of(context).maybePop(),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Row(children: [
                const Icon(Icons.add_rounded, size: 20, color: FC.red),
                const SizedBox(width: 6),
                Text('Add More Items', style: FC.t(14.5, w: FontWeight.w700, c: FC.red)),
              ])),
            ),
          ]),
        ),
        if (more.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 10),
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('Popular With Your Order', style: FC.t(16.5, w: FontWeight.w800, c: FC.title))),
              const SizedBox(height: 10),
              SizedBox(height: 168, child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: more.length,
                separatorBuilder: (_, __) => const SizedBox(width: 12),
                itemBuilder: (_, i) {
                  final d = more[i];
                  final (price, from) = menuPrice(d);
                  return GestureDetector(
                    onTap: () => showDishSheet(context, r, d).then((_) => _more()),
                    child: SizedBox(width: 118, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Stack(children: [
                        FoodPic('${d['image_full_url']}', w: 118, h: 96, radius: BorderRadius.circular(10)),
                        Positioned(right: 5, bottom: 5, child: Container(width: 28, height: 28, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle,
                            boxShadow: [BoxShadow(color: Color(0x33101828), blurRadius: 5)]), child: const Icon(Icons.add_rounded, size: 19, color: FC.red))),
                      ]),
                      const SizedBox(height: 6),
                      Text('${from ? 'From ' : ''}${rs(price)}', style: FC.t(13, w: FontWeight.w700, c: FC.ink)),
                      Text('${d['name'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: FC.t(12.5, c: FC.body, h: 1.3)),
                    ])),
                  );
                },
              )),
            ]),
          ),
        Container(
          margin: const EdgeInsets.only(top: 10),
          color: Colors.white,
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            _sum('Subtotal', rs(c.itemsTotal)),
            _sum('Delivery Charge', 'Shown at Checkout', muted: true),
          ]),
        ),
        const SizedBox(height: 16),
      ]),
      bottomNavigationBar: Container(
        color: Colors.white,
        padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + MediaQuery.of(context).padding.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text('Total', style: FC.t(16, w: FontWeight.w800, c: FC.ink)),
            Text(' (Food Bill)', style: FC.t(13, c: FC.grey)),
            const Spacer(),
            Text(rs(c.itemsTotal), style: FC.t(16, w: FontWeight.w800, c: FC.ink)),
          ]),
          const SizedBox(height: 10),
          _bigButton('Review Payment and Address', '', () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => CheckoutScreen(nav: widget.nav)))),
        ]),
      ),
    );
  }
}

Widget _sum(String a, String b, {bool bold = false, bool muted = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Text(a, style: FC.t(bold ? 16 : 14.5, w: bold ? FontWeight.w800 : FontWeight.w400, c: FC.ink)),
        const Spacer(),
        Text(b, style: FC.t(bold ? 16 : 14.5, w: bold ? FontWeight.w800 : FontWeight.w500, c: muted ? FC.grey : FC.ink)),
      ]),
    );

// ---------------------------------------------------------------- checkout

/// Checkout for menu restaurants, in clear sections: Delivery Address, Your Details, Payment Method, Order Summary.
/// The order goes to the Service Support Agent like the Order Form (Cash on Delivery), with the cart written out line by line,
/// so the rider buys exactly these dishes.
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

  String _orderText() => '${c.lines.map((l) => '${l.qty} × ${l.name}${l.details.isNotEmpty ? ' (${l.details})' : ''} = ${rs(l.total)}').join('\n')}'
      '\nFood Bill (menu prices): ${rs(c.itemsTotal)}';

  Future<void> _place() async {
    setState(() { error = null; missAddr = dest == null; });
    if (!FoodApi.signedIn) { widget.nav.page('/account'); return; }
    if (dest == null) { setState(() => error = 'Please choose where to deliver.'); return; }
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

  Widget _done() {
    final oid = '${done!['order_id'] ?? ''}';
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(child: Padding(padding: const EdgeInsets.all(24), child: Column(children: [
        const Spacer(),
        Container(width: 96, height: 96, decoration: const BoxDecoration(color: Color(0xFFECFDF3), shape: BoxShape.circle),
            child: const Icon(Icons.check_rounded, size: 52, color: OF.ok)),
        const SizedBox(height: 18),
        Text(oid.isNotEmpty ? 'Order #$oid Placed' : 'Order Placed', style: FC.t(21, w: FontWeight.w800, c: FC.title)),
        const SizedBox(height: 6),
        Text('Our Service Agent will confirm the delivery charge. You will get a notification.', textAlign: TextAlign.center, style: FC.t(14.5, c: FC.grey, h: 1.45)),
        const Spacer(),
        _bigButton('Track My Order', '', () => widget.nav.page(oid.isNotEmpty ? '/my-order/$oid' : '/my-orders')),
        TextButton(onPressed: () => Navigator.of(context).popUntil((x) => x.isFirst || x.settings.name == 'foodHome'),
            child: Text('Back to Restaurants', style: FC.t(14.5, w: FontWeight.w700, c: FC.ink))),
      ]))),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (done != null) return _done();
    final r = c.restaurant ?? {};
    final fee = quote != null ? num0(quote!['fee']) : 0;
    final km = num0(quote?['km']);
    final signed = FoodApi.signedIn || to.saved.isNotEmpty;
    return Scaffold(
      backgroundColor: const Color(0xFFF2F4F7),
      appBar: WhiteBar('Checkout', sub: R.name(r)),
      body: ListView(padding: const EdgeInsets.only(top: 10), children: [
        _section('Delivery Address', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AddressPicker(to: to, missing: missAddr, signedIn: signed, onAdd: () => widget.nav.page('/info?page=profile')),
          const SizedBox(height: 10),
          TextField(controller: note, maxLength: 150, style: FC.t(15, c: OF.text), decoration: ofBox('Note for Rider (Optional)').copyWith(counterText: '')),
        ]), icon: Icons.location_on_outlined),
        if (signed)
          _section('Your Details', Row(children: [
            Expanded(child: TextField(controller: name, style: FC.t(15.5, c: OF.text), decoration: ofBox('Name'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: phone, keyboardType: TextInputType.phone, style: FC.t(15.5, c: OF.text), decoration: ofBox('Mobile Number'))),
          ]), icon: Icons.person_outline_rounded),
        _section('Payment Method', Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: FC.red, width: 1.5)),
          child: Row(children: [
            const Icon(Icons.payments_outlined, color: FC.ink, size: 22),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Cash on Delivery', style: FC.t(15, w: FontWeight.w700, c: FC.ink)),
              Text('Pay the rider the food bill as on the restaurant receipt plus the delivery charge.', style: FC.t(12.5, c: FC.grey, h: 1.4)),
            ])),
            const Icon(Icons.radio_button_checked_rounded, color: FC.red),
          ]),
        ), icon: Icons.account_balance_wallet_outlined),
        _section('Order Summary', Column(children: [
          for (final l in c.lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 30, child: Text('${l.qty}×', style: FC.t(14.5, w: FontWeight.w600, c: FC.grey))),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.name, style: FC.t(14.5, c: OF.text)),
                  if (l.details.isNotEmpty) Text(l.details, style: FC.t(12, c: OF.muted)),
                ])),
                Text(rs(l.total), style: FC.t(14.5, c: OF.text)),
              ]),
            ),
          const Divider(height: 18, color: Color(0xFFEAECF0)),
          _sum('Subtotal (Food Bill)', rs(c.itemsTotal)),
          _sum('Delivery Charge${km > 0 ? ' · ${(km * 10).round() / 10} km' : ''}', dest == null ? 'Choose Address' : quoting ? '…' : fee > 0 ? rs(fee) : 'Agent Will Confirm', muted: fee <= 0),
          Padding(padding: const EdgeInsets.only(top: 2), child: Row(children: [
            const Icon(Icons.info_outline_rounded, size: 14, color: FC.grey),
            const SizedBox(width: 4),
            Expanded(child: Text('The Service Support Agent confirms the delivery charge. The food bill is as on the restaurant receipt.', style: FC.t(12, c: FC.grey, h: 1.4))),
          ])),
        ]), icon: Icons.receipt_long_outlined),
        if (error != null)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 10), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFEF3F2), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFFECDCA))),
            child: Text(error!, style: FC.t(13.5, c: const Color(0xFFB42318))),
          ),
      ]),
      bottomNavigationBar: Container(
        color: Colors.white,
        padding: EdgeInsets.fromLTRB(16, 10, 16, 10 + MediaQuery.of(context).padding.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text('Total', style: FC.t(16, w: FontWeight.w800, c: FC.ink)),
            Text(' (incl. Delivery Charge)', style: FC.t(12.5, c: FC.grey)),
            const Spacer(),
            Text(rs(c.itemsTotal + fee), style: FC.t(16, w: FontWeight.w800, c: FC.ink)),
          ]),
          const SizedBox(height: 10),
          _bigButton(signed ? 'Place Order' : 'Sign In to Place Order', '', busy ? null : _place, busy: busy),
        ]),
      ),
    );
  }
}
