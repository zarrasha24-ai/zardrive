// Native food stage 3 (owner, 11 Dec 2026): the simple Order Form, copied from zarrasha.store (ZrOrderForm).
// Shown for restaurants where admin has not switched on "Show menu to customers". The customer types the order, picks the
// address, sees the delivery charge estimate and sends it; the Service Support Agent confirms the charge.
// The customer app never opens the gallery or camera, so "Order Already Placed" takes the restaurant order number only.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'api.dart';
import 'cart.dart';
import 'lists.dart';
import 'ui.dart';

class OF {
  static const text = Color(0xFF101828), muted = Color(0xFF667085), line = Color(0xFFE4E7EC), box = Color(0xFFD0D5DD);
  static const warn = Color(0xFFD92D20), soft = Color(0xFFFFF4F4), softLine = Color(0xFFF4C7CC), ok = Color(0xFF067647);
}

String _key() {
  final r = math.Random.secure();
  return List.generate(12, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

String addressText(Map a) {
  final t = '${a['address'] ?? ''}'.trim();
  final extra = [
    if ('${a['house'] ?? ''}'.isNotEmpty && !t.contains('${a['house']}')) 'House ${a['house']}',
    if ('${a['road'] ?? ''}'.isNotEmpty && !t.contains('${a['road']}')) '${a['road']}',
    if ('${a['floor'] ?? ''}'.isNotEmpty) 'Floor ${a['floor']}',
  ].join(', ');
  return extra.isEmpty ? t : '$extra, $t';
}

IconData addressIconData(Map a) {
  final k = '${a['address_type'] ?? ''}'.toLowerCase();
  return k.contains('home') ? Icons.home_rounded : (k.contains('office') || k.contains('work')) ? Icons.business_rounded : Icons.place_rounded;
}

String _title(String s) => s.isEmpty ? 'Other' : s[0].toUpperCase() + s.substring(1);

/// The red "← Place Your Order" shell with the restaurant line (logo, name, Pickup Point, lock).
class OrderShell extends StatelessWidget {
  final Map<String, dynamic> r;
  final String title;
  final FoodNav nav;
  final Widget child;
  final Widget? bottom;
  const OrderShell({super.key, required this.r, required this.title, required this.nav, required this.child, this.bottom});

  @override
  Widget build(BuildContext context) {
    final logo = R.logo(r), name = R.name(r), addr = '${r['address'] ?? ''}';
    // the zarrasha.store layout: the normal red top (Back, Peshawar, menu), then the red "← Place Your Order" bar, the form,
    // the Send button above the bottom bar
    return FoodPage(
      nav: nav,
      child: Container(
        color: Colors.white,
        margin: const EdgeInsets.only(top: 8),
        child: Column(children: [
          Container(
            color: FC.red,
            child: SizedBox(height: 48, child: Row(children: [
              IconButton(onPressed: () => Navigator.of(context).maybePop(), tooltip: 'Back to Restaurants', icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20)),
              Text(title, style: FC.t(18, w: FontWeight.w800, c: Colors.white)),
            ])),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 20), children: [
              Row(children: [
                Container(
                  width: 40, height: 40, clipBehavior: Clip.antiAlias, alignment: Alignment.center,
                  decoration: BoxDecoration(color: const Color(0xFFFFF1F1), borderRadius: BorderRadius.circular(10)),
                  child: logo.isNotEmpty ? FoodPic(logo, w: 40, h: 40) : Text(name.isEmpty ? 'R' : name[0], style: FC.t(16, w: FontWeight.w800, c: FC.red)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(16.5, w: FontWeight.w800, c: OF.text, h: 1.25)),
                  Row(children: [
                    const Icon(Icons.location_on, size: 13, color: FC.red),
                    const SizedBox(width: 2),
                    Expanded(child: Text('${addr.isNotEmpty && addr != name ? '$addr · ' : ''}Pickup Point', maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(12, c: OF.muted))),
                  ]),
                ])),
                const Icon(Icons.lock_rounded, size: 16, color: Color(0xFFF5A623)),
              ]),
              child,
            ]),
          ),
          if (bottom != null) bottom!,
        ]),
      ),
    );
  }
}

InputDecoration ofBox(String hint, {bool red = false}) => InputDecoration(
      hintText: hint,
      hintStyle: FC.t(15, c: const Color(0xFF98A2B3)),
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: red ? OF.softLine : OF.box)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: FC.red, width: 1.5)),
    );

Widget ofLabel(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(t, style: FC.t(13.5, w: FontWeight.w700, c: const Color(0xFF475467))));

/// Where the order goes: one of the customer's saved addresses, or Current Location (with house / flat typed by the customer).
/// Shared by the order form and the menu checkout.
class DeliverTo extends ChangeNotifier {
  List<Map<String, dynamic>> saved = [];
  Object? pick; // saved address id, or 'here'
  (double, double)? here;
  String hereText = '';
  bool busy = false;
  String? problem;
  final extra = TextEditingController();
  DeliverTo() { extra.addListener(notifyListeners); }

  Map<String, dynamic>? get dest {
    if (pick == 'here' && here != null) {
      final t = [extra.text.trim(), hereText].where((x) => x.isNotEmpty).join(', ');
      return {'id': 'here', 'address': t, 'latitude': here!.$1, 'longitude': here!.$2};
    }
    final a = saved.where((x) => x['id'] == pick);
    return a.isEmpty ? null : a.first;
  }

  void choose(Object id) { pick = id; problem = null; notifyListeners(); }

  Future<void> useCurrent() async {
    problem = null;
    final f = FoodApi.locate;
    if (f == null) { problem = 'This phone cannot share its location here. Use Add Address instead.'; notifyListeners(); return; }
    busy = true; notifyListeners();
    final p = await f();
    if (p == null) {
      busy = false;
      problem = 'Location is off or not allowed. Turn on location for the app, or use Add Address.';
      notifyListeners();
      return;
    }
    final t = await FoodApi.placeName(p.$1, p.$2);
    here = p; hereText = t.isEmpty ? 'My current location' : t; pick = 'here'; busy = false;
    notifyListeners();
  }

  @override
  void dispose() { extra.dispose(); super.dispose(); }
}

/// Saved-address chips (Home, Office…), Current Location and Add Address.
class AddressPicker extends StatelessWidget {
  final DeliverTo to;
  final VoidCallback onAdd;
  final bool missing, signedIn;
  const AddressPicker({super.key, required this.to, required this.onAdd, this.missing = false, this.signedIn = true});

  Widget _chip(Widget icon, String label, bool on, VoidCallback? f) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: InkWell(
          onTap: f,
          borderRadius: BorderRadius.circular(99),
          child: Container(
            constraints: const BoxConstraints(minHeight: 38),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(color: on ? const Color(0xFFFFF7F7) : Colors.white, borderRadius: BorderRadius.circular(99),
                border: Border.all(color: on ? FC.red : OF.box, width: on ? 1.5 : 1)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              icon,
              const SizedBox(width: 5),
              Text(label, style: FC.t(14, w: on ? FontWeight.w700 : FontWeight.w500, c: on ? FC.red : const Color(0xFF344054))),
            ]),
          ),
        ),
      );

  Widget _box(String t) => Container(
        width: double.infinity, margin: const EdgeInsets.only(top: 8), padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: OF.box)),
        child: Text(t, style: FC.t(15, c: OF.text)),
      );

  @override
  Widget build(BuildContext context) {
    final d = to.dest;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: ofLabel('Deliver To')),
        if (signedIn)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextButton.icon(onPressed: onAdd, icon: const Icon(Icons.add_rounded, size: 18, color: FC.red),
                label: Text('Add Address', style: FC.t(13.5, w: FontWeight.w700, c: FC.red))),
          ),
      ]),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final s in to.saved)
          _chip(Icon(addressIconData(s), size: 16, color: s['id'] == to.pick ? FC.red : const Color(0xFF344054)), _title('${s['address_type'] ?? ''}'), s['id'] == to.pick, () => to.choose(s['id'])),
        _chip(to.busy ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: FC.red))
                : Icon(Icons.my_location_rounded, size: 16, color: to.pick == 'here' ? FC.red : const Color(0xFF344054)),
            'Current Location', to.pick == 'here', to.busy ? null : to.useCurrent),
      ])),
      if (to.pick == 'here' && to.here != null) ...[
        const SizedBox(height: 8),
        TextField(controller: to.extra, maxLength: 120, style: FC.t(15, c: OF.text), decoration: ofBox('House, flat or street (e.g. House 12, Street 4)').copyWith(counterText: '')),
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(to.hereText, maxLines: 1, overflow: TextOverflow.ellipsis, style: FC.t(12, c: OF.muted))),
      ] else if (d != null)
        _box(addressText(d))
      else
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('${missing ? '⚠ Choose where to deliver: ' : ''}${signedIn ? 'Tap Current Location, or Add Address to pick it on the map.' : 'Tap Current Location. Your saved addresses show after you sign in.'}',
              style: FC.t(missing ? 13 : 12.5, w: missing ? FontWeight.w700 : FontWeight.w400, c: missing ? OF.warn : OF.muted)),
        ),
      if (to.problem != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(to.problem!, style: FC.t(12.5, w: FontWeight.w600, c: OF.warn))),
    ]);
  }
}

/// The pink Delivery Charge card with the Food Bill and Total Time lines.
class ChargeCard extends StatelessWidget {
  final bool ready, busy;
  final Map<String, dynamic>? quote;
  final String waitText, foodBill;
  final List<Widget> extra;
  const ChargeCard({super.key, required this.ready, required this.busy, required this.quote, required this.waitText, required this.foodBill, this.extra = const []});

  @override
  Widget build(BuildContext context) {
    final fee = ready && quote != null ? num0(quote!['fee']) : 0;
    final km = num0(quote?['km']);
    final area = '${quote?['area'] ?? ''}';
    final sub = !ready ? waitText : area.isNotEmpty ? '$area · Area Charge · ' : km > 0 ? '${(km * 10).round() / 10} km · ' : '';
    return Container(
      margin: const EdgeInsets.only(top: 14),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: OF.line)),
      child: Column(children: [
        Container(
          color: OF.soft,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Container(width: 32, height: 32, alignment: Alignment.center, decoration: BoxDecoration(color: FC.red, borderRadius: BorderRadius.circular(9)),
                child: const Icon(Icons.delivery_dining_rounded, color: Colors.white, size: 20)),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Delivery Charge', style: FC.t(16, w: FontWeight.w800, c: const Color(0xFF8F1B00), h: 1.2)),
              Text.rich(TextSpan(children: [
                TextSpan(text: sub, style: FC.t(11.5, c: OF.muted)),
                if (ready) const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsets.only(right: 3), child: Icon(Icons.check_rounded, size: 13, color: OF.ok))),
                if (ready) TextSpan(text: 'Service Agent will confirm', style: FC.t(11.5, c: OF.muted)),
              ]), maxLines: 1, overflow: TextOverflow.ellipsis),
            ])),
            busy && ready
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: FC.red))
                : Text(fee > 0 ? rs(fee) : '—', style: FC.t(24, w: FontWeight.w800, c: FC.red)),
          ]),
        ),
        const Divider(height: 1, color: OF.softLine),
        ...extra,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(children: [
            Text('Food Bill', style: FC.t(15, c: OF.text)),
            const Spacer(),
            Text(foodBill, style: FC.t(15, w: foodBill.startsWith('Rs') ? FontWeight.w700 : FontWeight.w400, c: foodBill.startsWith('Rs') ? OF.text : OF.muted)),
          ]),
        ),
        Container(
          color: const Color(0xFFF9FAFB),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            const Icon(Icons.schedule_rounded, size: 17, color: Color(0xFF344054)),
            const SizedBox(width: 5),
            Text('Total Time', style: FC.t(15, c: const Color(0xFF344054))),
            const Spacer(),
            Text('45 to 60 Minutes', style: FC.t(15, w: FontWeight.w800, c: OF.text)),
          ]),
        ),
      ]),
    );
  }
}

class OrderFormScreen extends StatefulWidget {
  final Map<String, dynamic> restaurant;
  final FoodNav nav;
  const OrderFormScreen({super.key, required this.restaurant, required this.nav});
  @override
  State<OrderFormScreen> createState() => _OrderFormScreenState();
}

class _OrderFormScreenState extends State<OrderFormScreen> {
  String type = 'agent_orders';
  final details = TextEditingController(), ref = TextEditingController(), name = TextEditingController(), phone = TextEditingController(), note = TextEditingController();
  final detailsFocus = FocusNode();
  final to = DeliverTo();
  Map<String, dynamic>? quote;
  bool quoting = false, busy = false;
  List<String> miss = [];
  String? error;
  Map<String, dynamic>? done;
  String acctName = '', acctPhone = '';
  final String key = _key();
  int get rid => int.tryParse('${widget.restaurant['id']}') ?? 0;

  @override
  void initState() {
    super.initState();
    for (final c in [details, ref, phone]) { c.addListener(_changed); }
    to.addListener(_changed);
    _loadAccount();
  }

  @override
  void dispose() {
    for (final c in [details, ref, name, phone, note]) { c.dispose(); }
    to.dispose();
    detailsFocus.dispose();
    super.dispose();
  }

  Future<void> _loadAccount() async {
    if (!FoodApi.signedIn && FoodApi.override == null) return;
    try {
      final l = await FoodApi.addresses();
      final u = await FoodApi.customer();
      if (!mounted) return;
      acctName = [u['f_name'], u['l_name']].where((x) => x != null && '$x'.trim().isNotEmpty).join(' ').trim();
      acctPhone = '${u['phone'] ?? ''}'.trim();
      setState(() {
        to.saved = l;
        if (name.text.isEmpty) name.text = acctName;
        if (phone.text.isEmpty) phone.text = acctPhone;
        to.pick ??= l.isNotEmpty ? l.first['id'] : null;
      });
      _quote();
    } catch (_) {}
  }

  bool get pickup => type == 'pickup_only';
  bool get hasOrder => pickup ? (ref.text.trim().isNotEmpty || details.text.trim().length >= 2) : details.text.trim().length >= 2;
  Map<String, dynamic>? get dest => to.dest;
  String get _where => '${to.pick}|${to.here}';
  bool get ready => hasOrder && dest != null;

  String? _quotedFor;
  void _changed() {
    if (miss.isNotEmpty) setState(() => miss = _missing().map((m) => m[0]).toList());
    if (ready && _quotedFor != _where) _quote();
    setState(() {});
  }

  Future<void> _quote() async {
    final d = dest;
    if (!ready || d == null) return;
    _quotedFor = _where;
    setState(() => quoting = true);
    final q = await FoodApi.quote(rid, num0(d['latitude']), num0(d['longitude']));
    if (mounted) setState(() { quote = q; quoting = false; });
  }

  List<List<String>> _missing() => [
        if (!pickup && details.text.trim().length < 2) ['details', 'Order details: type what you want'],
        if (pickup && ref.text.trim().isEmpty) ['details', 'Restaurant order number'],
        if (dest == null) ['address', 'Delivery address: tap Current Location or Add Address'],
        if (FoodApi.signedIn && phone.text.replaceAll(RegExp(r'[^0-9]'), '').length < 10) ['phone', 'Mobile number the rider can call, e.g. 0300 1234567'],
      ];

  Future<void> _send() async {
    final m = _missing();
    setState(() { miss = m.map((x) => x[0]).toList(); error = null; });
    if (m.isNotEmpty) {
      setState(() => error = 'Please complete:\n${m.map((x) => '• ${x[1]}').join('\n')}');
      if (m.first[0] == 'details') detailsFocus.requestFocus();
      return;
    }
    if (!FoodApi.signedIn) { widget.nav.page('/account'); return; }
    final d = dest!;
    final nm = name.text.trim(), ph = phone.text.trim();
    final digits = (String s) => s.replaceAll(RegExp(r'[^0-9]'), '');
    final other = (nm.isNotEmpty && nm != acctName) || (ph.isNotEmpty && !digits(ph).endsWith(digits(acctPhone).length >= 10 ? digits(acctPhone).substring(digits(acctPhone).length - 10) : '#'));
    final contact = other ? 'Contact for this order: ${[nm, ph].where((x) => x.isNotEmpty).join(', ')}' : '';
    final noteAll = [contact, note.text.trim()].where((x) => x.isNotEmpty).join(' | ');
    setState(() => busy = true);
    try {
      final j = await FoodApi.post('/zr/request', {
        'restaurant_id': '$rid', 'request_type': type, 'details': details.text.trim(), 'rest_ref': pickup ? ref.text.trim() : '',
        'address': addressText(d), 'latitude': '${d['latitude']}', 'longitude': '${d['longitude']}',
        if (nm.isNotEmpty) 'contact_name': nm.length > 100 ? nm.substring(0, 100) : nm,
        if (ph.isNotEmpty) 'contact_phone': ph.length > 20 ? ph.substring(0, 20) : ph,
        'note': noteAll.length > 300 ? noteAll.substring(0, 300) : noteAll, 'request_key': key, 'source': 'app',
      });
      if (!mounted) return;
      if (j is Map && j['ok'] == true) {
        setState(() => done = Map<String, dynamic>.from(j));
      } else {
        setState(() => error = '${(j is Map ? j['message'] : null) ?? 'Could not send. Please try again.'}');
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _segment() => Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: const Color(0xFFF2F4F7), borderRadius: BorderRadius.circular(11)),
        child: Row(children: [
          for (final t in const [['agent_orders', 'New Order'], ['pickup_only', 'Order Already Placed']])
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => type = t[0]),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                  decoration: BoxDecoration(color: type == t[0] ? FC.red : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                  alignment: Alignment.center,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(t[0] == 'agent_orders' ? Icons.shopping_bag_outlined : Icons.receipt_long_outlined, size: 17, color: type == t[0] ? Colors.white : const Color(0xFF344054)),
                    const SizedBox(width: 5),
                    Flexible(child: Text(t[1], maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: FC.t(14, w: type == t[0] ? FontWeight.w700 : FontWeight.w500, c: type == t[0] ? Colors.white : const Color(0xFF344054)))),
                  ]),
                ),
              ),
            ),
        ]),
      );

  Widget _orderBox() {
    final red = miss.contains('details');
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFFFFBFB), borderRadius: BorderRadius.circular(14), border: Border.all(color: red ? OF.warn : OF.softLine, width: red ? 3 : 2)),
      child: !pickup
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.edit_rounded, size: 18, color: FC.red),
                const SizedBox(width: 6),
                Expanded(child: Text('Type Order Details', style: FC.t(16, w: FontWeight.w800, c: FC.red))),
                Text('${details.text.length} / 1000', style: FC.t(11, c: OF.muted)),
              ]),
              const SizedBox(height: 6),
              TextField(controller: details, focusNode: detailsFocus, minLines: 4, maxLines: 8, maxLength: 1000, style: FC.t(16, c: OF.text, h: 1.5),
                  decoration: ofBox('e.g.\n2 plates special haleem\n4 naan, 1 raita', red: true).copyWith(counterText: '')),
              const SizedBox(height: 4),
              Text(red ? '⚠ Type your order details here.' : 'One item per line. Our rider orders exactly this.',
                  style: FC.t(13, w: red ? FontWeight.w700 : FontWeight.w400, c: red ? OF.warn : OF.muted)),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.receipt_long_rounded, size: 18, color: FC.red),
                const SizedBox(width: 6),
                Text('Your Order at the Restaurant', style: FC.t(15, w: FontWeight.w800, c: FC.red)),
              ]),
              const SizedBox(height: 6),
              TextField(controller: ref, maxLength: 60, style: FC.t(16, c: OF.text), decoration: ofBox('Order No. e.g. HG-221').copyWith(counterText: '')),
              const SizedBox(height: 4),
              Text('Type the order number on your restaurant receipt. Our rider shows it at pickup.', style: FC.t(12, c: OF.muted)),
            ]),
    );
  }

  Widget _done() {
    final d = done!;
    final oid = '${d['order_id'] ?? ''}';
    return Column(children: [
      const SizedBox(height: 18),
      const Icon(Icons.check_circle_rounded, size: 52, color: OF.ok),
      Text(oid.isNotEmpty ? 'Order #$oid Placed' : 'Order Sent', style: FC.t(18, w: FontWeight.w800, c: OF.text)),
      const SizedBox(height: 4),
      Text('Our Service Agent will confirm the delivery charge. You will get a notification.', textAlign: TextAlign.center, style: FC.t(13.5, c: OF.muted)),
      ChargeCard(ready: num0(d['fee']) > 0, busy: false, quote: d, waitText: '', foodBill: 'As on the Restaurant Receipt'),
      const SizedBox(height: 16),
      SizedBox(width: double.infinity, height: 48, child: FilledButton(
        style: FilledButton.styleFrom(backgroundColor: FC.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        onPressed: () => widget.nav.page(oid.isNotEmpty ? '/my-order/$oid' : '/my-orders'),
        child: Text('Track My Order', style: FC.t(16, w: FontWeight.w800, c: Colors.white)),
      )),
      TextButton(onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst || r.settings.name == 'foodHome'),
          child: Text('Back to Restaurants', style: FC.t(14.5, w: FontWeight.w700, c: FC.red))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.restaurant;
    if (done != null) return OrderShell(r: r, title: 'Order Placed', nav: widget.nav, child: _done());
    final signed = FoodApi.signedIn || to.saved.isNotEmpty;
    return OrderShell(
      r: r,
      title: 'Place Your Order',
      nav: widget.nav,
      bottom: Container(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        color: Colors.white,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: double.infinity, height: 54, child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: FC.red, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            onPressed: busy ? null : _send,
            child: busy ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                : Text('Send Order · Cash on Delivery', style: FC.t(17, w: FontWeight.w800, c: Colors.white)),
          )),
          if (!signed) Padding(padding: const EdgeInsets.only(top: 4), child: Text('You sign in or sign up when you tap Send.', style: FC.t(11.5, c: OF.muted))),
        ]),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _segment(),
        _orderBox(),
        if (signed) ...[
          ofLabel('Your Details'),
          Row(children: [
            Expanded(child: TextField(controller: name, maxLength: 100, style: FC.t(16, c: OF.text), decoration: ofBox('Name').copyWith(counterText: ''))),
            const SizedBox(width: 6),
            Expanded(child: TextField(controller: phone, maxLength: 20, keyboardType: TextInputType.phone, style: FC.t(16, c: OF.text),
                decoration: ofBox('Mobile Number', red: miss.contains('phone')).copyWith(counterText: ''))),
          ]),
          const SizedBox(height: 4),
          Text(miss.contains('phone') ? '⚠ Add a mobile number the rider can call, e.g. 0300 1234567.' : 'Change these if the order is for someone else.',
              style: FC.t(12, w: miss.contains('phone') ? FontWeight.w700 : FontWeight.w400, c: miss.contains('phone') ? OF.warn : OF.muted)),
        ],
        AddressPicker(to: to, missing: miss.contains('address'), signedIn: signed, onAdd: () => widget.nav.page('/info?page=profile')),
        const SizedBox(height: 10),
        TextField(controller: note, maxLength: 150, style: FC.t(15, c: OF.text), decoration: ofBox('Note for Rider (Optional)').copyWith(counterText: '')),
        ChargeCard(ready: ready, busy: quoting, quote: quote,
            waitText: !hasOrder ? 'Shows after you type your order' : 'Shows after you choose the address',
            foodBill: pickup ? 'Already Paid' : 'As on the Restaurant Receipt'),
        if (error != null)
          Container(
            margin: const EdgeInsets.only(top: 12), padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFEF3F2), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFFECDCA))),
            child: Text(error!, style: FC.t(13.5, c: const Color(0xFFB42318), h: 1.45)),
          ),
      ]),
    );
  }
}
