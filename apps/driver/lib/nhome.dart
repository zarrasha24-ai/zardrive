// update nhm1 (owner, 2 Jan 2027: "go native home" — exact copy of the existing Driver App Home, no new screens).
// While the Home shows the Trip Radar with nothing near and nothing being carried, the page sends the exact place, size, colour and
// words of every part of the screen ({"cmd":"nhome", ...}). This widget draws the same screen with the phone's own drawing, so the
// radar and the header no longer run inside the web page. Taps are handed back to the same web buttons (window.zrNHomeTap).
// Anything the page does not send (jobs on the radar, stops, menus, sheets) stays the web screen: the page then sends show 0.
import 'dart:math' as math;
import 'package:flutter/material.dart';

typedef NHomeTap = void Function(String sel, bool keep);

/// 'rgb(1, 2, 3)' / 'rgba(1, 2, 3, .5)' / '#rrggbb' → Color (null for none / transparent)
Color? cssColor(Object? v, [double op = 1]) {
  final s = (v ?? '').toString().trim();
  if (s.isEmpty || s == 'none' || s == 'transparent') return null;
  if (s.startsWith('#') && s.length == 7) {
    final n = int.tryParse(s.substring(1), radix: 16);
    return n == null ? null : Color(0xFF000000 | n).withValues(alpha: op.clamp(0, 1).toDouble());
  }
  final m = RegExp(r'rgba?\(([^)]*)\)').firstMatch(s);
  if (m == null) return null;
  final p = m.group(1)!.split(RegExp(r'[,\s/]+')).where((x) => x.isNotEmpty).map((x) => double.tryParse(x) ?? 0).toList();
  if (p.length < 3) return null;
  final a = (p.length > 3 ? p[3] : 1.0) * op;
  if (a <= 0) return null;
  return Color.fromARGB((a.clamp(0, 1) * 255).round(), p[0].round(), p[1].round(), p[2].round());
}

/// CSS box-shadow list → Flutter shadows ('rgba(0,0,0,.35) 0px 4px 14px 0px, …')
List<BoxShadow> cssShadows(Object? v) {
  final s = (v ?? '').toString();
  if (s.isEmpty || s == 'none') return const [];
  final out = <BoxShadow>[];
  for (final m in RegExp(r'(rgba?\([^)]*\))\s+(-?[\d.]+)px\s+(-?[\d.]+)px\s+(-?[\d.]+)px(?:\s+(-?[\d.]+)px)?').allMatches(s)) {
    final c = cssColor(m.group(1));
    if (c == null) continue;
    out.add(BoxShadow(color: c, offset: Offset(double.parse(m.group(2)!), double.parse(m.group(3)!)),
        blurRadius: double.parse(m.group(4)!), spreadRadius: double.tryParse(m.group(5) ?? '0') ?? 0));
  }
  return out;
}

/// 'linear-gradient(145deg, rgb(…), rgb(…))' → Flutter gradient
Gradient? cssGradient(Object? v) {
  final s = (v ?? '').toString();
  if (!s.startsWith('linear-gradient')) return null;
  final deg = double.tryParse(RegExp(r'\((-?[\d.]+)deg').firstMatch(s)?.group(1) ?? '180') ?? 180;
  final cols = RegExp(r'rgba?\([^)]*\)').allMatches(s).map((m) => cssColor(m.group(0))).whereType<Color>().toList();
  if (cols.length < 2) return null;
  // CSS angle: 0deg points up, clockwise
  final r = (deg - 90) * math.pi / 180;
  return LinearGradient(begin: Alignment(-math.cos(r), -math.sin(r)), end: Alignment(math.cos(r), math.sin(r)), colors: cols);
}

FontWeight cssWeight(Object? w) {
  final n = ((w is num ? w : int.tryParse('$w') ?? 400) / 100).round().clamp(1, 9);
  return FontWeight.values[n - 1];
}

double _d(Object? v, [double f = 0]) => v is num ? v.toDouble() : double.tryParse('$v') ?? f;
Rect _r(Map b) { final r = (b['r'] as List).map(_d).toList(); return Rect.fromLTWH(r[0], r[1], r[2], r[3]); }

class NHome extends StatefulWidget {
  const NHome({super.key, required this.spec, required this.onTap});
  final Map<String, dynamic> spec;
  final NHomeTap onTap;
  @override
  State<NHome> createState() => _NHomeState();
}

class _NHomeState extends State<NHome> with SingleTickerProviderStateMixin {
  // the radar moves for 10 seconds only (like the web screen: app open, back on screen, going online), then stays still
  late final AnimationController _mv = AnimationController(vsync: this, duration: const Duration(seconds: 10));
  int _lastMv = 0;

  @override
  void initState() { super.initState(); _checkMv(); }
  @override
  void didUpdateWidget(NHome old) { super.didUpdateWidget(old); _checkMv(); }
  void _checkMv() {
    final mv = _d(widget.spec['mv']).round();
    if (mv == 1 && _lastMv != 1) _mv.forward(from: 0);
    _lastMv = mv;
  }
  @override
  void dispose() { _mv.dispose(); super.dispose(); }

  Widget _text(Map b, {TextAlign? align}) {
    final ta = '${b['ta']}';
    return Text('${b['s'] ?? ''}', maxLines: 1, softWrap: false,
        overflow: b['ell'] == 1 ? TextOverflow.ellipsis : TextOverflow.visible,
        textAlign: align ?? (ta == 'center' ? TextAlign.center : ta == 'right' || ta == 'end' ? TextAlign.right : TextAlign.left),
        style: TextStyle(color: cssColor(b['fg']), fontSize: _d(b['fs'], 14), fontWeight: cssWeight(b['fw']), letterSpacing: _d(b['ls']), height: 1.2));
  }

  BoxDecoration _deco(Map b, {bool topOnly = false}) {
    final rad = (b['rad'] as List? ?? const [0, 0]).map(_d).toList();
    final br = topOnly
        ? BorderRadius.only(bottomLeft: Radius.circular(rad[1]), bottomRight: Radius.circular(rad[1]), topLeft: Radius.circular(rad[0]), topRight: Radius.circular(rad[0]))
        : BorderRadius.circular(rad[0]);
    final bw = _d(b['bw']);
    return BoxDecoration(color: cssColor(b['bg']), gradient: cssGradient(b['bgi']), borderRadius: br, boxShadow: cssShadows(b['sh']),
        border: bw > 0 && cssColor(b['bc']) != null ? Border.all(color: cssColor(b['bc'])!, width: bw) : null);
  }

  Widget _tap(Map b, Widget child, {bool keep = false}) {
    final sel = '${b['sel'] ?? ''}';
    if (sel.isEmpty) return child;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => widget.onTap(sel, keep), child: child);
  }

  Widget _part(Map b) {
    final r = _r(b);
    final k = '${b['k']}';
    Widget w;
    switch (k) {
      case 'top':
        w = DecoratedBox(decoration: _deco(b, topOnly: true));
        break;
      case 'z':
        w = DecoratedBox(decoration: _deco(b), child: Center(child: Text('Z', style: TextStyle(color: cssColor(b['fg']), fontSize: _d(b['fs'], 17), fontWeight: cssWeight(b['fw']), height: 1))));
        break;
      case 'pin':
        w = CustomPaint(painter: _PinPainter(cssColor(b['fg']) ?? const Color(0xFF32D583)));
        break;
      case 'dot':
        w = DecoratedBox(decoration: _deco(b), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 9), child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: cssColor(b['dc']) ?? const Color(0xFFD0D5DD))),
          const SizedBox(width: 5),
          Flexible(child: Text('${b['s']}', maxLines: 1, style: TextStyle(color: cssColor(b['fg']), fontSize: _d(b['fs'], 11.5), fontWeight: cssWeight(b['fw']), height: 1))),
        ])));
        break;
      case 'menu':
        w = _tap(b, CustomPaint(painter: _MenuPainter(cssColor(b['fg']) ?? Colors.white)));
        break;
      case 'seg':
        w = Opacity(opacity: _d(b['op'], 1).clamp(0, 1).toDouble(), child: DecoratedBox(decoration: _deco(b)));
        break;
      case 'btn':
        w = _tap(b, Opacity(opacity: _d(b['op'], 1).clamp(0, 1).toDouble(), child: DecoratedBox(decoration: _deco(b), child: Center(child: _text(b, align: TextAlign.center)))), keep: true);
        break;
      case 'go':
        w = _tap(b, DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, color: cssColor(b['bg']), gradient: cssGradient(b['bgi']), boxShadow: cssShadows(b['sh'])), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('${b['s']}', style: TextStyle(color: cssColor(b['fg']), fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 2, height: 1)),
          const SizedBox(height: 5),
          Text('${b['s2']}', style: TextStyle(color: cssColor(b['fg']), fontSize: 12, fontWeight: FontWeight.w600, height: 1.2)),
        ])));
        break;
      case 'card':
        w = DecoratedBox(decoration: _deco(b));
        break;
      case 'tap':
        w = _tap(b, const SizedBox.expand());
        break;
      case 'place':
        w = DecoratedBox(decoration: _deco(b), child: CustomPaint(painter: _PlacePainter(cssColor(b['ic']) ?? const Color(0xFFB42318))));
        break;
      default:
        w = _text(b);
    }
    // the Online label keeps its natural width (the phone's letters can be a hair wider than the page's)
    if (k == 'dot') return Positioned(left: r.left, top: r.top, height: r.height, child: w);
    return Positioned(left: r.left, top: r.top, width: r.width, height: r.height, child: w);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    final parts = (s['b'] as List? ?? const []).whereType<Map>().where((b) => b['r'] is List && (b['r'] as List).length == 4).toList();
    final bottom = _d(s['bottom'], 600);
    final svg = (s['svg'] as Map?) ?? const {};
    // drawing order as on the web page: the radar first, then the Trip Radar words, the card, GO and the header on top
    final under = parts.where((b) => b['k'] != 'top' && b['k'] != 'z' && b['k'] != 'pin' && b['k'] != 'dot' && b['k'] != 'menu' && b['k'] != 'go' && b['k'] != 'tap').toList();
    final go = parts.where((b) => b['k'] == 'go').toList();
    final head = parts.where((b) => b['k'] == 'top' || b['k'] == 'z' || b['k'] == 'pin' || b['k'] == 'dot' || b['k'] == 'menu' || (b['k'] == 'text' && _r(b).top < _headBottom(parts))).toList();
    final taps = parts.where((b) => b['k'] == 'tap').toList();
    return Positioned(left: 0, right: 0, top: 0, height: bottom, child: ClipRect(child: ColoredBox(
      color: cssColor(s['bg']) ?? Colors.black,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned(left: _d(svg['x']), top: _d(svg['y']), child: RepaintBoundary(child: AnimatedBuilder(
          animation: _mv,
          builder: (_, __) => CustomPaint(size: Size.zero, painter: _RadarPainter((svg['p'] as List? ?? const []).whereType<Map>().toList(), _mv.isAnimating ? _mv.value * 10 : -1)),
        ))),
        ...under.where((b) => !head.contains(b)).map(_part),
        ...taps.map(_part),
        ...go.map(_part),
        ...head.map(_part),
      ]),
    )));
  }

  double _headBottom(List<Map> parts) {
    for (final b in parts) { if (b['k'] == 'top') return _r(b).bottom; }
    return 0;
  }
}

/// the web radar's circles, lines, km labels, sweep and "you" dot, drawn at the same places with the same colours
class _RadarPainter extends CustomPainter {
  _RadarPainter(this.p, this.t);
  final List<Map> p;
  final double t;   // seconds into the 10-second movement, or -1 when still

  @override
  void paint(Canvas c, Size _) {
    for (final e in p) {
      final cls = '${e['cls'] ?? ''}';
      final ping = cls.contains('rd-png'), me = cls.contains('rd-mep'), swp = cls.contains('swp');
      double op = 1, sc = 1, rot = 0;
      if (ping || me) {
        if (t < 0) continue;   // hidden when the radar is still, like the web page
        final dur = ping ? 3.0 : 2.0, delay = cls.contains('rd-png2') ? 1.5 : 0.0, times = cls.contains('rd-png2') ? 2 : ping ? 3 : 5;
        final tt = t - delay;
        if (tt < 0 || tt >= dur * times) continue;
        final f = (tt % dur) / dur, ease = 1 - math.pow(1 - f, 3).toDouble();
        if (ping) { sc = .08 + (1 - .08) * ease; op = f < .8 ? .55 + (.08 - .55) * (ease / .8).clamp(0, 1).toDouble() : .08 * (1 - (f - .8) / .2); }
        else { sc = .5 + ease; op = .5 * (1 - ease); }
      }
      if (swp && t >= 0) rot = (t / 4) * 2 * math.pi;
      final cx = _d(e['cx']), cy = _d(e['cy']);
      c.save();
      if (swp && rot != 0) { final o = _center(); c.translate(o.dx, o.dy); c.rotate(rot); c.translate(-o.dx, -o.dy); }
      if (sc != 1) { c.translate(cx, cy); c.scale(sc); c.translate(-cx, -cy); }
      final fill = cssColor(e['fill'], _d(e['fo'], 1) * op), stroke = cssColor(e['st'], _d(e['so'], 1) * op), sw = _d(e['sw'], 1);
      switch ('${e['t']}') {
        case 'circle':
          final r = _d(e['rr']);
          final g = (e['grad'] as List?)?.whereType<List>().toList();
          if (g != null && g.length >= 2) {
            // Light Mode: the radar's soft face (white in the middle to a light tint at the edge)
            c.drawCircle(Offset(cx, cy), r, Paint()..shader = RadialGradient(colors: g.map((s) => cssColor(s[1], _d(s[2], 1) * op) ?? const Color(0x00000000)).toList(),
                stops: g.map((s) => _d(s[0])).toList()).createShader(Rect.fromCircle(center: Offset(cx, cy), radius: r)));
          } else if (fill != null && '${e['fill']}' != 'rgb(0, 0, 0)') {
            c.drawCircle(Offset(cx, cy), r, Paint()..color = fill);
          }
          if (stroke != null) {
            final pt = Paint()..color = stroke..style = PaintingStyle.stroke..strokeWidth = sw;
            final da = '${e['da'] ?? ''}'.split(RegExp(r'[ ,]+')).map((x) => double.tryParse(x) ?? 0).where((x) => x > 0).toList();
            if (da.length >= 2) {
              final circ = 2 * math.pi * r;
              for (double a = 0; a < circ; a += da[0] + da[1]) {
                c.drawArc(Rect.fromCircle(center: Offset(cx, cy), radius: r), a / r, math.min(da[0], circ - a) / r, false, pt);
              }
            } else {
              c.drawCircle(Offset(cx, cy), r, pt);
            }
          }
          break;
        case 'line':
          if (stroke != null) c.drawLine(Offset(_d(e['x1']), _d(e['y1'])), Offset(_d(e['x2']), _d(e['y2'])), Paint()..color = stroke..strokeWidth = sw);
          break;
        case 'rect':
          final rr = RRect.fromRectAndRadius(Rect.fromLTWH(_d(e['x']), _d(e['y']), _d(e['w']), _d(e['h'])), Radius.circular(_d(e['rx'])));
          if (fill != null) c.drawRRect(rr, Paint()..color = fill);
          if (stroke != null) c.drawRRect(rr, Paint()..color = stroke..style = PaintingStyle.stroke..strokeWidth = sw);
          break;
        case 'text':
          final tp = TextPainter(text: TextSpan(text: '${e['s']}', style: TextStyle(fontFamily: 'Roboto', color: fill ?? Colors.white, fontSize: _d(e['fs'], 11), fontWeight: cssWeight(e['fw']))), textDirection: TextDirection.ltr)..layout();
          // text-anchor middle, y is the baseline
          tp.paint(c, Offset(_d(e['x']) - tp.width / 2, _d(e['y']) - tp.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
          break;
        case 'path':
          final w = _wedge('${e['d']}');
          if (w != null) {
            final g = (e['grad'] as List?)?.whereType<List>().toList();
            final pt = Paint();
            if (g != null && g.length >= 2) {
              final b = w.getBounds();
              pt.shader = LinearGradient(colors: g.map((s) => cssColor(s[1], _d(s[2], 1) * op) ?? const Color(0x00000000)).toList(), stops: g.map((s) => _d(s[0])).toList()).createShader(b);
            } else if (fill != null) {
              pt.color = fill;
            }
            c.drawPath(w, pt);
          }
          break;
      }
      c.restore();
    }
  }

  Offset _center() {
    for (final e in p) { if ('${e['t']}' == 'circle') return Offset(_d(e['cx']), _d(e['cy'])); }
    return Offset.zero;
  }

  /// the sweep: 'M cx,cy L x1,y1 A r,r 0 0 1 x2,y2 Z'
  Path? _wedge(String d) {
    final n = RegExp(r'-?[\d.]+').allMatches(d).map((m) => double.parse(m.group(0)!)).toList();
    if (n.length < 11) return null;
    final cx = n[0], cy = n[1], x1 = n[2], y1 = n[3], r = n[4], x2 = n[9], y2 = n[10];
    return Path()..moveTo(cx, cy)..lineTo(x1, y1)..arcToPoint(Offset(x2, y2), radius: Radius.circular(r), clockwise: n[8] == 1, largeArc: n[7] == 1)..close();
  }

  @override
  bool shouldRepaint(_RadarPainter o) => o.t != t || !identical(o.p, p);
}

/// the filled location pin beside the driver's name (green when location is on, grey when off)
class _PinPainter extends CustomPainter {
  _PinPainter(this.c);
  final Color c;
  @override
  void paint(Canvas cv, Size s) {
    final k = s.width / 24;
    cv.scale(k);
    final p = Path()
      ..moveTo(12, 2)..cubicTo(8.13, 2, 5, 5.13, 5, 9)..cubicTo(5, 14.2, 12, 22, 12, 22)..cubicTo(12, 22, 19, 14.2, 19, 9)..cubicTo(19, 5.13, 15.87, 2, 12, 2)..close()
      ..addOval(Rect.fromCircle(center: const Offset(12, 9), radius: 2.5));
    p.fillType = PathFillType.evenOdd;
    cv.drawPath(p, Paint()..color = c);
  }
  @override
  bool shouldRepaint(_PinPainter o) => o.c != c;
}

/// the three-line menu button
class _MenuPainter extends CustomPainter {
  _MenuPainter(this.c);
  final Color c;
  @override
  void paint(Canvas cv, Size s) {
    final pt = Paint()..color = c..strokeWidth = 2.6..strokeCap = StrokeCap.round;
    final ox = (s.width - 24) / 2, oy = (s.height - 24) / 2;
    for (final y in [7.0, 12.0, 17.0]) { cv.drawLine(Offset(ox + 4, oy + y), Offset(ox + 20, oy + y), pt); }
  }
  @override
  bool shouldRepaint(_MenuPainter o) => o.c != c;
}

/// the outline place pin in the Add a Place card
class _PlacePainter extends CustomPainter {
  _PlacePainter(this.c);
  final Color c;
  @override
  void paint(Canvas cv, Size s) {
    cv.translate((s.width - 20) / 2, (s.height - 20) / 2);
    cv.scale(20 / 24);
    final pt = Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = 1.9 * 24 / 20..strokeJoin = StrokeJoin.round..strokeCap = StrokeCap.round;
    final p = Path()
      ..moveTo(12, 21)..cubicTo(12, 21, 5, 14.8, 5, 9.5)..arcToPoint(const Offset(19, 9.5), radius: const Radius.circular(7))..cubicTo(19, 14.8, 12, 21, 12, 21)..close();
    cv.drawPath(p, pt);
    cv.drawCircle(const Offset(12, 9.5), 2.5, pt);
  }
  @override
  bool shouldRepaint(_PlacePainter o) => o.c != c;
}
