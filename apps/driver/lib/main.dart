// ZarDrive Driver: the Android app opens the ZarDrive driver screens, with location and phone links handled by Android.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:app_links/app_links.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'bio.dart';
import 'gmap.dart';
import 'push.dart';
import 'ntrip.dart';
import 'nreq.dart';   // update nrq1: ride requests drawn by the app
import 'nhome.dart';   // update nhm1: the Home drawn by the app (exact copy of the web Home)
import 'package:google_maps_flutter/google_maps_flutter.dart' show LatLng;
/// update v222 (owner, 31 Dec 2026: "make 2.2.2"): the menu shows the build too, e.g. "App 2.2.2 (199)", so everyone sees which app a phone has
const _buildNo = String.fromEnvironment('BUILD_NO');

// The same app shell builds ZarDrive and the Zarrasha rides beta apps: values come from --dart-define at build time.
const String startUrl = String.fromEnvironment('START_URL', defaultValue: 'https://zardrive.zarrasha.com/driver');
const String ourHost = String.fromEnvironment('OUR_HOST', defaultValue: 'zardrive.zarrasha.com');
const String appTitle = String.fromEnvironment('APP_TITLE', defaultValue: 'ZarDrive Driver');
// GMAP=1 when the build has a Google Maps key: the web screens may then open Google's native map (free inside the app)
const bool gmapOn = String.fromEnvironment('GMAP') == '1' || String.fromEnvironment('GMAP') == 'true';
// Pilot builds show a small "Pilot Test Run" label in the corner (empty in other builds)
const String pilotTag = String.fromEnvironment('PILOT_TAG');
const int brandColor = int.fromEnvironment('BRAND_COLOR', defaultValue: 0xFF111418);
// FOOD=1: the Zarrasha Rider app for every rider (owner, 2 Dec 2026) — opens the Zarrasha Food rider screens and carries the food
// app's phone parts (location while on duty, Setup, Phone check) through the "zr/food" channel; the page talks to it as window.ZRNative.
const bool foodApp = String.fromEnvironment('FOOD') == '1';
const String foodBase = String.fromEnvironment('FOOD_BASE', defaultValue: 'https://admin.zarrasha.com/beta');
const MethodChannel food = MethodChannel('zr/food');

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ZarDriveApp());
}

class ZarDriveApp extends StatelessWidget {
  const ZarDriveApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appTitle,
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(brandColor), useMaterial3: true),
      home: const Shell(),
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  final SpeechToText _stt = SpeechToText();
  final FlutterTts _tts = FlutterTts();
  bool _sttReady = false;
  // update 675 (owner, 6 Dec 2026: "check below footer area … and upper header area where time"): the phone's status bar and button
  // bar follow the page — Zarrasha red normally, green in Dark Mode (the page sends its colour on ZRBar)
  Color _bar = const Color(0xFFC91312);
  Future<void> _toPage(String js) async { try { await web.runJavaScript(js); } catch (_) {} }
  Future<void> _say(String msg) async {
    try {
      final j = jsonDecode(msg) as Map<String, dynamic>;
      await _tts.stop();
      if (j['stop'] == true) return;
      final lang = (j['lang'] as String?) ?? 'en-US';
      if (await _tts.isLanguageAvailable(lang) == true) { await _tts.setLanguage(lang); } else { await _tts.setLanguage('en-US'); }
      await _tts.setSpeechRate(0.48);
      await _tts.awaitSpeakCompletion(true);
      await _tts.speak((j['text'] as String?) ?? '');
      await _toPage("window.zrSaid && zrSaid(" + jsonEncode(j['id'] ?? '') + ")");
    } catch (_) { await _toPage("window.zrSaid && zrSaid('')"); }
  }
  Future<void> _speak(String msg) async {
    if (msg == 'stop') { try { await _stt.stop(); } catch (_) {} return; }
    final mic = await Permission.microphone.request();
    if (!mic.isGranted) { await _toPage("window.zrSpeech && zrSpeech(null, 'denied')"); return; }
    if (!_sttReady) {
      try {
        _sttReady = await _stt.initialize(onError: (e) => _toPage('window.zrSpeech && zrSpeech(null, ${jsonEncode(e.errorMsg)})'));
      } catch (_) { _sttReady = false; }
    }
    if (!_sttReady) { await _toPage("window.zrSpeech && zrSpeech(null, 'unavailable')"); return; }
    try {
      await _stt.listen(
        onResult: (r) {
          if (!r.finalResult) return;
          final words = r.alternates.map((a) => a.recognizedWords).where((w) => w.trim().isNotEmpty).toList();
          if (words.isEmpty && r.recognizedWords.trim().isNotEmpty) words.add(r.recognizedWords);
          _toPage('window.zrSpeech && zrSpeech(${jsonEncode(words)})');
        },
        localeId: 'en_PK',
        listenFor: const Duration(seconds: 8),
        pauseFor: const Duration(seconds: 3),
      );
    } catch (_) { await _toPage("window.zrSpeech && zrSpeech(null, 'unavailable')"); }
  }
  // update ntv1 (owner, 30 Dec 2026: "Go native trip … shift screens from server to native app"): the page hands an ordinary
  // trip to the phone's own trip screens; it keeps sending the location and gets the result back on window.zrNTrip(act, data)
  final ValueNotifier<LatLng?> _nPosV = ValueNotifier<LatLng?>(null);
  bool _nOpen = false;
  final ValueNotifier<Map<String, dynamic>> _nAttnV = ValueNotifier<Map<String, dynamic>>(const {});
  void _nPos(String raw) { try { final j = jsonDecode(raw) as Map; _nPosV.value = LatLng((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble()); } catch (_) {} }
  Future<void> _nTrip(String raw) async {
    if (_nOpen || !mounted) return;
    Map<String, dynamic> j; try { j = Map<String, dynamic>.from(jsonDecode(raw) as Map); } catch (_) { return; }
    if (j['pos'] is Map) _nPos(jsonEncode(j['pos']));
    _nOpen = true; _nAttnV.value = const {};
    String? sent;
    Future<void> back(String act, [Object? data]) async { sent = act; await _toPage('window.zrNTrip && zrNTrip(${jsonEncode(act)}, ${jsonEncode(data)})'); }
    try {
      await Navigator.of(context).push(PageRouteBuilder(transitionDuration: Duration.zero, reverseTransitionDuration: Duration.zero, pageBuilder: (_, __, ___) => NTripScreen(start: j, toPage: back, pos: _nPosV, gps: bridge?.gps.stream, attn: _nAttnV, queue: (q) => _toPage('window.zrNTripQ && zrNTripQ(${jsonEncode(q)})'), perf: (k, ms, x) => _toPage('window.zrNTripPerf && zrNTripPerf(${jsonEncode(k)}, $ms, ${jsonEncode(x)})'))));
    } finally { _nOpen = false; if (sent == null) await _toPage("window.zrNTrip && zrNTrip('web', null)"); }
  }
  // update nrq1 (owner, 2 Jan 2027: "Go native request"): a ride request full screen, drawn by the phone; a won ride goes straight to the
  // app's own Proceed to Pick-Up screen (the page's trip layer loads underneath and keeps sending the location, as before)
  bool _rOpen = false;
  // update nhm1: the Home the page hands over (null = the web Home shows)
  final ValueNotifier<Map<String, dynamic>?> _nHomeV = ValueNotifier(null);
  void _nHome(String raw) {
    try {
      final j = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      _nHomeV.value = j['show'] == 1 ? j : null;
    } catch (_) { _nHomeV.value = null; }
  }
  void _nHomeTap(String sel, bool keep) {
    if (!keep) _nHomeV.value = null;   // the web screen the button opens shows at once
    _toPage('window.zrNHomeTap && zrNHomeTap(${jsonEncode(sel)}, ${keep ? 1 : 0})');
  }

  Future<void> _nReq(String raw) async {
    if (_rOpen || _nOpen || !mounted) return;
    Map<String, dynamic> j; try { j = Map<String, dynamic>.from(jsonDecode(raw) as Map); } catch (_) { return; }
    if (j['req'] is! Map) return;
    if (j['pos'] is Map) _nPos(jsonEncode(j['pos']));
    _rOpen = true; NReqResult? res;
    try {
      res = await Navigator.of(context).push<NReqResult>(PageRouteBuilder(transitionDuration: Duration.zero, reverseTransitionDuration: Duration.zero, pageBuilder: (_, __, ___) => NReqScreen(start: j, pos: _nPosV, perf: (k, ms, x) => _toPage('window.zrNTripPerf && zrNTripPerf(${jsonEncode(k)}, $ms, ${jsonEncode(x)})'))));
    } finally { _rOpen = false; }
    final act = res?.act ?? 'close';
    if (act == 'won' && res?.data is Map && (res!.data as Map)['status'] != null && mounted) {
      final t = Map<String, dynamic>.from(res.data as Map);
      _nTrip(jsonEncode({'cmd': 'ntrip', 't0': DateTime.now().millisecondsSinceEpoch, 'base': j['base'], 'fast': j['fast'], 'tok': j['tok'], 'trip': t, 'rate_tags': j['rate_tags'], 'block': j['block'],
        'nav': {'from': navTo(t['from_lat'], t['from_lng']), 'to': navTo(t['to_lat'], t['to_lng'])}, 'pos': j['pos']}));   // not awaited: it stays open for the whole trip
    }
    await _toPage('window.zrNReq && zrNReq(${jsonEncode(act)}, ${jsonEncode({'id': (j['req'] as Map)['id'], ...?(res?.data is Map ? Map<String, dynamic>.from(res!.data as Map) : null)})})');
  }
  final bio = BioLock(); // fingerprint / face unlock
  late final WebViewController web;
  bool loading = true;
  GBridge? bridge; // Google's map (only in builds with a Google key)
  bool offline = false;
  DateTime? lastBack;

  bool _isOurs(Uri u) => (foodApp && u.host.endsWith('zarrasha.com')) || u.host == ourHost || u.host.endsWith('openstreetmap.org') || u.host == 'unpkg.com' || u.host.endsWith('googleapis.com') || u.host.endsWith('gstatic.com') || u.host.endsWith('google.com');

  Future<void> _openOutside(Uri u) async {
    if (!await launchUrl(u, mode: LaunchMode.externalApplication)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open this link')));
    }
  }

  @override
  void initState() {
    super.initState();
    // rider Panic records sound in the page: the page asks for the microphone, the app asks Android, then lets the page use it
    web = WebViewController(onPermissionRequest: (req) async {
      if (req.types.contains(WebViewPermissionResourceType.microphone)) {
        final s = await Permission.microphone.request();
        if (s.isGranted) { await req.grant(); } else { await req.deny(); }
      } else {
        await req.deny();
      }
    })
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(gmapOn ? Colors.transparent : Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        // show the page as soon as it can be used, not after every map tile has arrived
        onProgress: (p) {
          if (p >= 60 && loading && mounted) setState(() { loading = false; });
        },
        onPageStarted: (_) { bridge?.pageStarted(); },
        onPageFinished: (_) {
          if (loading && mounted) setState(() { loading = false; });
          if (foodApp) { _natToPage(); _sbToPage(); }
          _pushToPage();   // update 446: the page sends the push token to the server once signed in
        },
        onWebResourceError: (e) {
          if ((e.isForMainFrame ?? false) && mounted) setState(() { offline = true; loading = false; });
        },
        onNavigationRequest: (r) {
          final u = Uri.tryParse(r.url);
          if (u == null) return NavigationDecision.prevent;
          if ((u.scheme == 'https' || u.scheme == 'http') && _isOurs(u)) return NavigationDecision.navigate;
          _openOutside(u);
          return NavigationDecision.prevent;
        },
      ));
    final p = web.platform;
    if (p is AndroidWebViewController) {
      p.setMediaPlaybackRequiresUserGesture(false);
      p.setTextZoom(100); // the phone's font size setting must not break the layout
      // <input type="file"> in the page (application documents): take a photo or choose one
      p.setOnShowFileSelector((params) async {
        final src = await showModalBottomSheet<ImageSource>(context: context, builder: (c) => SafeArea(child: Wrap(children: [
          ListTile(leading: const Icon(Icons.photo_camera), title: const Text('Take a photo'), onTap: () => Navigator.pop(c, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library), title: const Text('Choose from gallery'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
        ])));
        if (src == null) return <String>[];
        final x = await ImagePicker().pickImage(source: src, maxWidth: 1400, imageQuality: 80);
        return x == null ? <String>[] : <String>[Uri.file(x.path).toString()];
      });
      p.setGeolocationPermissionsPromptCallbacks(
        onShowPrompt: (request) async {
          // Google Play: the location notice comes before Android's location question (food rider app)
          if (foodApp && !(await Permission.locationWhenInUse.isGranted)) {
            if (!mounted) return GeolocationPermissionsResponse(allow: false, retain: false);
            final go = await _locNotice();
            if (!go) return GeolocationPermissionsResponse(allow: false, retain: false);
          }
          final s = await Permission.locationWhenInUse.request();
          return GeolocationPermissionsResponse(allow: s.isGranted, retain: s.isGranted);
        },
      );
    }
    if (gmapOn) {
      bridge = GBridge(web, () => context);
      // tells the page from the very start that the app draws Google's map underneath (version 2)
      web.addJavaScriptChannel('ZRGMap2', onMessageReceived: (_) {});
    }
    // one channel for the page: food rider commands start with "f_" (session, phone check …); the rest are map commands
    if (gmapOn || foodApp) {
      if (gmapOn) web.addJavaScriptChannel('ZRNTrip1', onMessageReceived: (_) {});   // update ntv1: tells the page this app draws trip screens itself
      if (gmapOn) web.addJavaScriptChannel('ZRNReq1', onMessageReceived: (_) {});   // update nrq1: tells the page this app draws ride requests itself
      if (foodApp) web.addJavaScriptChannel('ZRNHome1', onMessageReceived: (_) {});   // update nhm1: tells the page this app draws the Home itself
      web.addJavaScriptChannel('ZRNative', onMessageReceived: (m) {
        if (foodApp && m.message.startsWith('{"cmd":"f_')) { _foodMsg(m.message); return; }
        if (m.message.startsWith('{"cmd":"npos"')) { _nPos(m.message); return; }   // update ntv1
        if (m.message.startsWith('{"cmd":"ntrip"')) { _nTrip(m.message); return; }   // update ntv1: the trip screens drawn by the phone
        if (m.message.startsWith('{"cmd":"nreq"')) { _nReq(m.message); return; }   // update nrq1: a ride request drawn by the phone
        if (m.message.startsWith('{"cmd":"nhome"')) { _nHome(m.message); return; }   // update nhm1: the Home drawn by the phone
        if (m.message.startsWith('{"cmd":"nattn"')) { try { _nAttnV.value = Map<String, dynamic>.from(jsonDecode(m.message) as Map); } catch (_) {} return; }   // alert / fake location / safety check
        bridge?.onMessage(m.message);
      });
    }
    if (foodApp) {
      food.setMethodCallHandler((c) async { if (c.method == 'pos') { if (c.arguments is Map) bridge?.gps.add(c.arguments as Map); return null; }   // update jrk3: GPS straight to the trip map
        if (c.method == 'resumed') { await _natToPage(); await _toPage('window.ZRNativeChanged && window.ZRNativeChanged()'); _sbCheck(); } return null; });
      food.invokeMethod('init', {'base': foodBase, 'push': Push.on}).catchError((_) {});
      _natT = Timer.periodic(const Duration(seconds: 30), (_) => _natToPage());   // update 677 (765: every 30 s to save battery; the page still hears at once on resume)
      _sbT = Timer.periodic(const Duration(hours: 6), (_) => _sbCheck());   // update 817 (battery): every 6 h; also on every app open
      Future.delayed(const Duration(seconds: 8), _sbCheck);
    }
    // fingerprint / face unlock: the page's Settings switch talks to the app here
    web.addJavaScriptChannel('ZRBio', onMessageReceived: (m) => _bioMsg(m.message));
    web.addJavaScriptChannel('ZRBar', onMessageReceived: (m) {
      final h = m.message.trim().replaceFirst('#', '');
      final v = int.tryParse(h, radix: 16);
      if (h.length != 6 || v == null || !mounted) return;
      final c = Color(0xFF000000 | v);
      if (c != _bar) setState(() { _bar = c; });
    });
    // update 509: ride requests read aloud by the phone (ZRSay) and the rider's spoken "Accept" / "Skip" heard by the phone (ZRSpeak)
    web.addJavaScriptChannel('ZRSay', onMessageReceived: (m) => _say(m.message));
    web.addJavaScriptChannel('ZRSpeak', onMessageReceived: (m) => _speak(m.message));
    WidgetsBinding.instance.addObserver(this);
    bio.load().then((_) { if (mounted) bio.unlock(appTitle); });
    _start();
    if (foodApp) {
      // the food app's own Setup screen asks for the permissions one at a time; push starts after the first screen is shown
      Future.delayed(const Duration(seconds: 3), () => Push.start((_) => _pushToPage()));
    } else {
      // one question at a time (owner, 30 Nov 2026: the rider app never asked for notifications): Android shows only one
      // permission box at once, so location is asked first and the notification question right after it
      Permission.locationWhenInUse.request().whenComplete(() => Push.start((_) => _pushToPage()));   // update 446: Firebase push
    }
  }

  /// The same location notice as the native Setup screen (Allow Location During Duty Time).
  Future<bool> _locNotice() async {
    const lines = ['✅  Orders And Rides Near You', '✅  Customers And Support See You Coming', '✅  SOS Sends Your Live Place In An Emergency',
      '⛔  Never Collected After You Go Offline', '⛔  Never Sold, Shared Or Used For Adverts'];
    final r = await showDialog<bool>(context: context, barrierDismissible: false, builder: (c) => AlertDialog(
      title: const Text('Allow Location During Duty Time'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('$appTitle collects your location to send you orders and rides near you, show customers and Zarrasha Support where you are on a trip, '
          'and share your live place if you press SOS. This happens even when the app is closed or not in use, but only during your duty time, while you are Online. '
          'Your location is never sold, never shared or used for adverts, and never collected after you go Offline.'),
        const SizedBox(height: 12),
        for (final l in lines) Padding(padding: const EdgeInsets.only(top: 4), child: Text(l, style: TextStyle(fontWeight: l.startsWith('⛔') ? FontWeight.bold : FontWeight.normal, color: l.startsWith('⛔') ? const Color(0xFFB42318) : null))),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not Now')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Continue')),
      ],
    ));
    return r == true;
  }

  // open the app at once; the location question is asked at the same time, not before.
  // With Google's map the page is told (ZRGMap/2 in the browser name) that the app draws the map underneath.
  Future<void> _start() async {
    if (gmapOn || foodApp) {
      try {
        final ua = await web.getUserAgent();
        var tag = gmapOn ? ' ZRGMap/2' : '';
        // the food rider screens know the phone app by this name (version shown on the admin's Device page)
        if (foodApp) { final st = await _nat('status'); final v = (st['version'] ?? '').toString(); tag += ' ZarrashaRiderNative/${v.isEmpty ? '2' : v} ZarrashaRiderFlutter ZRAppName/${Uri.encodeComponent(appTitle)}'; }   // the page shows the installed app's name
        await web.setUserAgent('${ua ?? ''}$tag'.trim());
      } catch (_) {}
    }
    // update dop1 (owner, 26 Dec 2026): opened from the customer app's "Open ZarRide Driver App" button -> the Apply screen
    Uri first = Uri.parse(startUrl);
    try { final l = await _links.getInitialLink(); final t = l == null ? null : _deepTarget(l); if (t != null) first = t; } catch (_) {}
    _linkSub = _links.uriLinkStream.listen((l) { final t = _deepTarget(l); if (t != null) web.loadRequest(t); }, onError: (_) {});
    await web.loadRequest(first);
  }

  final AppLinks _links = AppLinks();
  StreamSubscription<Uri>? _linkSub;

  // only zarridedriver://open?to=apply; anything else is ignored
  Uri? _deepTarget(Uri l) {
    if (l.scheme != 'zarridedriver' || l.host != 'open') return null;
    if (l.queryParameters['to'] == 'apply') return Uri.parse('$foodBase/apply/');
    return null;
  }

  // food rider app: the phone's push address is sent to Zarrasha by the app itself (once per login)
  void _foodPush() { final t = Push.token; if (foodApp && t != null && t.isNotEmpty) food.invokeMethod('pushToken', {'push': t}).catchError((_) {}); }

  // update 446: hand the push token to the page (only token characters ever go into the script)
  // update 581: the page hears whether this phone has a push address, and the problem if not (also every 30 seconds with the phone status)
  void _pushInfo() {
    web.runJavaScript('window.zrPushInfo && window.zrPushInfo(${jsonEncode({'on': Push.on, 'ok': Push.token != null, 'err': Push.err, 'perm': Push.perm})})').catchError((_) {});
  }

  void _pushToPage() {
    _foodPush();
    // update 581: the page hears whether this phone has a push address, and the problem if not
    _pushInfo();
    final t = Push.token;
    if (t == null || !RegExp(r'^[A-Za-z0-9:_\-]{20,255}$').hasMatch(t)) return;
    web.runJavaScript("window.zrPushToken && window.zrPushToken('$t')").catchError((_) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) bio.paused();
    if (s == AppLifecycleState.resumed) { bio.resumed(); if (bio.locked.value) bio.unlock(appTitle); }
    // update 681 (owner, 6 Dec 2026: "battery consumption is very high"): while the app is in the background or the screen is off, the screens
    // stop their own checks and animations (the phone's location service and order alerts keep working on their own); they wake up on return
    if (s == AppLifecycleState.paused) { _toPage('window.zrBg && zrBg(1)'); _natT?.cancel(); _natT = null; }
    if (s == AppLifecycleState.resumed) {
      _toPage('window.zrBg && zrBg(0)');
      if (foodApp && _natT == null) { _natToPage(); _natT = Timer.periodic(const Duration(seconds: 30), (_) => _natToPage()); }
    }
  }

  // ---- food rider app (owner, 2 Dec 2026): the page's window.ZRNative.* calls arrive here as {"cmd":"f_…"} messages
  Timer? _natT;
  Future<Map<String, dynamic>> _nat(String m) async {
    try { final r = await food.invokeMethod<String>(m); return r == null ? <String, dynamic>{} : jsonDecode(r) as Map<String, dynamic>; } catch (_) { return <String, dynamic>{}; }
  }
  /// Phone status (permissions, GPS, battery saver) and the phone's make / model go to the page, which reads them as ZRNative.status() / device().
  Future<void> _natToPage() async {
    if (!foodApp) return;
    final st = await _nat('status'), dev = await _nat('device');
    // battery saver flag for every screen (the ZarRide trip map follows less often below 20 % battery)
    await _toPage('window.zrHasFix = true; window.zrSaver = ${st['saver'] == true}; window.zrNatSet && window.zrNatSet(${jsonEncode({'st': st, 'dev': dev, 'ver': '${st['version'] ?? ''}${_buildNo.isEmpty ? '' : ' ($_buildNo)'}'})})');
    _pushInfo();
  }
  // ---- Shorebird (owner, 3 Dec 2026: "check why Shorebird is not pushing the update"): the rider app keeps running for duty, so a downloaded
  // patch was never applied. The app now checks and downloads, then the page offers "Update Ready · Restart Now"; the menu shows the patch number.
  final _sb = ShorebirdUpdater();
  Timer? _sbT;
  int? _sbPatch;
  bool _sbReady = false, _sbBusy = false;
  Future<void> _sbToPage() async {
    if (!foodApp) return;
    await _toPage('window.zrAppUpd && window.zrAppUpd(${jsonEncode({'patch': _sbPatch, 'ready': _sbReady, 'on': _sb.isAvailable})})');
  }
  Future<void> _sbCheck() async {
    if (!foodApp || _sbBusy) return;
    _sbBusy = true;
    try {
      if (_sb.isAvailable) {
        try { _sbPatch = (await _sb.readCurrentPatch())?.number; } catch (_) {}
        var st = await _sb.checkForUpdate();
        if (st == UpdateStatus.outdated) { try { await _sb.update(); } catch (_) {} st = await _sb.checkForUpdate(); }
        _sbReady = st == UpdateStatus.restartRequired;
      }
    } catch (_) { /* no network or no patch service: try again later */ }
    _sbBusy = false;
    await _sbToPage();
  }

  Future<void> _foodMsg(String raw) async {
    Map<String, dynamic> m;
    try { m = jsonDecode(raw) as Map<String, dynamic>; } catch (_) { return; }
    int n(Object? v) => (v is num) ? v.toInt() : int.tryParse('$v') ?? 0;
    try {
      switch (m['cmd']) {
        case 'f_session': await food.invokeMethod('session', {'token': (m['token'] ?? '').toString(), 'active': n(m['active']), 'carrying': n(m['carrying'])}); _foodPush(); break;
        case 'f_logout': await food.invokeMethod('logout'); break;
        case 'f_check': await food.invokeMethod('phoneCheck'); break;
        case 'f_setup': await food.invokeMethod('setup'); break;
        case 'f_secure': await food.invokeMethod('secure', {'on': n(m['on'])}); break;
        case 'f_open': await food.invokeMethod('openUrl', {'url': (m['url'] ?? '').toString()}); break;
        case 'f_hello': await _natToPage(); break;
        case 'f_restart': await food.invokeMethod('restart'); break;   // Update Ready · Restart Now
        case 'f_update': await _sbCheck(); break;
        case 'f_sleep': await food.invokeMethod('sleep', {'on': n(m['on']), 'freeze': n(m['freeze'])}); break;   // update 817 Sleep Mode
        case 'f_idle': await food.invokeMethod('idle', {'on': n(m['on'])}); break;   // update 817 Screen Saver = asleep while open
        case 'f_fix':   // update 836y: the phone's own GPS reading (with the fake-location flag) for the trip screens
          final r = await food.invokeMethod<String>('fix');
          if (r != null && r.startsWith('{')) await _toPage('window.zrNatFix && window.zrNatFix($r)');
          break;
        case 'f_keep': await food.invokeMethod('keepOn', {'on': n(m['on'])}); await food.invokeMethod('follow', {'on': n(m['on'])}); break;   // update jrk3: GPS stays on during a trip (one reading a second)
          // update scr1: screen stays on during a trip
        case 'f_carry': await food.invokeMethod('carryMode', {'sec': n(m['sec'])}); break;   // update vlt1: carrying location interval from Zarrasha
        case 'f_locmode': await food.invokeMethod('locMode', {'std': n(m['std'])}); break;   // update lmd1: car drivers send the location every 7 s
        case 'f_stopring': await food.invokeMethod('stopRing'); break;   // owner (4 Dec 2026): Skip / Accept / any tap in the app stops the phone ringing (published to live)
      }
    } catch (_) { /* the phone could not do it; the page carries on */ }
  }

  @override
  void dispose() {
    _natT?.cancel();
    _sbT?.cancel();
    _linkSub?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // 'status' asks, 'on' / 'off' switches; the page is told the result (can this phone do it, is it on)
  Future<void> _bioMsg(String m) async {
    if (m == 'on' || m == 'off') await bio.setOn(m == 'on', appTitle);
    try { await web.runJavaScript('window.ZD && ZD.bio && ZD.bio.got(${bio.can}, ${bio.on})'); } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Stack(children: [
        _body(context),
        ValueListenableBuilder<bool>(
          valueListenable: bio.locked,
          builder: (_, l, __) => l ? BioLockScreen(title: appTitle, color: brandColor, onUnlock: () => bio.unlock(appTitle)) : const SizedBox.shrink(),
        ),
      ]);

  /// Zarrasha Rider (owner, 3 Dec 2026: "red colour on phone is gone, footer moved upward"): the status bar is Zarrasha red with
  /// white icons, like the Kotlin app; the page sits between the status bar and the phone's buttons.
  Widget _frame(Widget child) {
    if (!foodApp) return SafeArea(child: child);
    final red = _bar;   // update 675: Zarrasha red, or green in Dark Mode
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // owner (3 Dec 2026): the phone's button bar under the footer is Zarrasha red too, like the customer app
      value: SystemUiOverlayStyle(statusBarColor: red, statusBarIconBrightness: Brightness.light, statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: red, systemNavigationBarIconBrightness: Brightness.light, systemNavigationBarDividerColor: red,
          systemNavigationBarContrastEnforced: false, systemStatusBarContrastEnforced: false),   // owner: solid red like the customer app (no light layer from Android)
      child: ColoredBox(color: red, child: SafeArea(child: ColoredBox(color: Colors.white, child: child))),
    );
  }

  Widget _body(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop || bio.locked.value) return;
        // the page goes back one screen (window.zrBack); on its main screen, press back twice to leave the app
        var handled = false;
        try {
          final r = (await web.runJavaScriptReturningResult('window.zrBack ? (window.zrBack() ? 1 : 0) : -1')).toString();
          handled = r == '1' || r == '1.0';
          // pages without their own back (older ZarDrive screens): browser history
          if ((r == '-1' || r == '-1.0') && await web.canGoBack()) { web.goBack(); return; }
        } catch (_) {
          handled = false;
        }
        if (handled) return;
        // food rider app: like the Kotlin app, back on the main screen keeps the app running (duty and location continue)
        if (foodApp) { try { await food.invokeMethod('background'); } catch (_) {} return; }
        final now = DateTime.now();
        if (lastBack != null && now.difference(lastBack!) < const Duration(seconds: 2)) {
          SystemNavigator.pop();
          return;
        }
        lastBack = now;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Press back again to close'), duration: Duration(seconds: 2)));
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: _frame(Stack(children: [
            // Google's map is drawn only while the page uses it (the page turns it on in Settings); otherwise nothing runs underneath
            if (bridge != null)
              ValueListenableBuilder<bool>(
                valueListenable: bridge!.layoutSeen,
                builder: (_, seen, __) => seen ? BaseMap(bridge: bridge!) : const SizedBox.shrink(),
              ),
            if (bridge != null)
              ValueListenableBuilder<bool>(
                valueListenable: bridge!.layoutSeen,
                builder: (_, seen, __) => ValueListenableBuilder<List<Rect>>(
                  valueListenable: bridge!.rects,
                  builder: (_, rects, __) => HitFilter(on: seen, rects: rects, child: WebViewWidget(controller: web)),
                ),
              )
            else
              WebViewWidget(controller: web),
            if (foodApp)
              ValueListenableBuilder<Map<String, dynamic>?>(
                valueListenable: _nHomeV,
                builder: (_, h, __) => h == null ? const SizedBox.shrink() : Positioned.fill(child: Stack(children: [NHome(spec: h, onTap: _nHomeTap)])),
              ),
            if (loading) const Center(child: CircularProgressIndicator()),
            if (pilotTag != '')
              Positioned(
                left: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: const BoxDecoration(color: Color(0xE6F79009), borderRadius: BorderRadius.only(topRight: Radius.circular(8))),
                    child: const Text(pilotTag, style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
                  ),
                ),
              ),
            if (offline)
              Container(
                color: Colors.white,
                padding: const EdgeInsets.all(24),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Text('No internet connection', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  const Text('Check your mobile data or Wi-Fi, then try again.', textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: const Color(brandColor), minimumSize: const Size.fromHeight(52)),
                    onPressed: () { setState(() { offline = false; loading = true; }); web.reload(); },
                    child: const Text('Try again'),
                  ),
                ]),
              ),
          ])),
      ),
    );
  }
}
