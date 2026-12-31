// ZarDrive: the Android app opens the ZarDrive passenger screens, with location and phone links handled by Android.
import 'dart:async';
import 'dart:convert';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'bio.dart';
import 'food/api.dart';
import 'food/food.dart';
import 'gmap.dart';
import 'push.dart';
import 'ctrip.dart';

/// update c048 (owner, 31 Dec 2026: "similar customer app"): the Menu shows the app version and build, e.g. "App 0.4.8 (3203)"
const _appVer = String.fromEnvironment('APP_VER');
const _buildNo = String.fromEnvironment('BUILD_NO');

// The same app shell builds ZarDrive and the Zarrasha rides beta apps: values come from --dart-define at build time.
const String _startDef = String.fromEnvironment('START_URL', defaultValue: 'https://zardrive.zarrasha.com/app');
const String _hostDef = String.fromEnvironment('OUR_HOST', defaultValue: 'zardrive.zarrasha.com');
// update aps2 (owner said publish, 27 Dec 2026): the live app was built to open zarrasha.store/go. Like the ZarRide Driver App it now
// opens admin.zarrasha.com/go/ first and keeps zarrasha.store/go only as the backup (done in code, so the Shorebird patch keeps the release values).
const bool _storeBuild = _startDef == 'https://zarrasha.store/go';
const String startUrl = _storeBuild ? 'https://admin.zarrasha.com/go/' : _startDef;
const String ourHost = _storeBuild ? 'admin.zarrasha.com' : _hostDef;
const String appTitle = String.fromEnvironment('APP_TITLE', defaultValue: 'ZarDrive');
// update 628 (one app "Zarrasha Rides"): more of our own addresses that open inside the app (comma list, e.g. zarrasha.store); empty in other builds
const String _alsoDef = String.fromEnvironment('ALSO_HOSTS');
const String alsoHosts = _storeBuild ? 'zarrasha.store,www.zarrasha.store,admin.zarrasha.com' : _alsoDef;
// update aps1 (owner, 27 Dec 2026): every app works from admin.zarrasha.com first, like the ZarRide Driver App. Only if that address
// does not answer (no connection or a server error on the main page) does the app try this backup address once (e.g. zarrasha.store/go).
const String _backupDef = String.fromEnvironment('BACKUP_URL');
const String backupUrl = _storeBuild && _backupDef == '' ? 'https://zarrasha.store/go' : _backupDef;
// GMAP=1 when the build has a Google Maps key: the web screens may then open Google's native map (free inside the app)
const bool gmapOn = String.fromEnvironment('GMAP') == '1' || String.fromEnvironment('GMAP') == 'true';
// Pilot builds show a small "Pilot Test Run" label in the corner (empty in other builds)
const String pilotTag = String.fromEnvironment('PILOT_TAG');
const int brandColor = int.fromEnvironment('BRAND_COLOR', defaultValue: 0xFFC8102E);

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
  bool _sttReady = false;
  Future<void> _toPage(String js) async { try { await web.runJavaScript(js); } catch (_) {} }
  Future<void> _speak(String msg) async {
    if (msg == 'stop') { try { await _stt.stop(); } catch (_) {} return; }
    // update 662 (owner, 6 Dec 2026: "strictly no access to gallery or any other"): the customer app never asks for the microphone
    if (msg.isNotEmpty) { await _toPage("window.zrSpeech && zrSpeech(null, 'denied')"); return; }
    final mic = await Permission.microphone.status;
    if (!mic.isGranted) { await _toPage("window.zrSpeech && zrSpeech(null, 'denied')"); return; }
    if (!_sttReady) {
      try {
        _sttReady = await _stt.initialize(
          onError: (e) => _toPage('window.zrSpeech && zrSpeech(null, ${jsonEncode(e.errorMsg)})'),
          onStatus: (st) => _toPage('window.zrSpeechState && zrSpeechState(${jsonEncode(st)})'));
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
        listenFor: const Duration(seconds: 12),
        pauseFor: const Duration(seconds: 3),
      );
    } catch (_) { await _toPage("window.zrSpeech && zrSpeech(null, 'unavailable')"); }
  }
  final bio = BioLock(); // fingerprint / face unlock
  Completer<String>? _locWait; // Current Location for the native order form
  late final WebViewController web;
  bool loading = true;
  GBridge? bridge; // Google's map (only in builds with a Google key)
  bool offline = false;
  bool _onBackup = false;   // update aps1: the backup address is tried only once per app start
  bool _mainOk = false;     // update aps3: the main screen opened once – from then on the backup is never used this session
  // update aps1: the main address (admin.zarrasha.com) failed – try the backup once, otherwise show the offline screen
  // update aps3 (owner: "Order Food / Book a Ride open only on the second tap"): the backup is used only when the MAIN SCREEN itself
  // cannot be reached when the app starts (no answer, no connection, server error) – never for a page opened later by a tap
  void _mainFailed(String failedUrl, {bool hard = true}) {
    if (!mounted) return;
    final f = Uri.tryParse(failedUrl);
    if (!hard) return;   // a small loading hiccup is not "admin is down"
    if (backupUrl.isNotEmpty && !_onBackup && !_mainOk && f != null && f.host == ourHost && f.path == Uri.parse(startUrl).path) {
      _onBackup = true;
      setState(() { loading = true; offline = false; });
      web.loadRequest(Uri.parse(backupUrl));
      return;
    }
    setState(() { offline = true; loading = false; });
  }
  DateTime? lastBack;

  // Native food screens (beta build only, FOOD_NATIVE=1): zarrasha.store/home opens the Flutter food Home; other food pages stay on the web.
  void _foodNative(String url) {
    if (!foodNativeOn || !mounted) return;
    final u = Uri.tryParse(url);
    if (u == null || !FoodNative.isHome(u)) return;
    // a sign-in link (zr_sso) is finished by the page first, then the native Home opens; the page says whether the customer is signed in
    Future.delayed(Duration(milliseconds: u.queryParameters.containsKey('zr_sso') ? 3000 : 0), () async {
      if (!mounted) return;
      var signed = false;
      try { signed = '${await web.runJavaScriptReturningResult("localStorage.getItem('token') ? 1 : 0")}'.contains('1'); } catch (_) {}
      // stage 3: the native order form and checkout send with the same sign-in as the page
      try {
        var t = '${await web.runJavaScriptReturningResult("localStorage.getItem('token') || ''")}';
        if (t.length > 1 && t.startsWith('"') && t.endsWith('"')) t = t.substring(1, t.length - 1);
        FoodApi.token = t == 'null' ? '' : t;
      } catch (_) {}
      if (!mounted) return;
      final nav = FoodNav(
        signedIn: signed,
        web: (to) { Navigator.of(context).popUntil((r) => r.isFirst); web.loadRequest(Uri.parse(to)); },
        ride: () { Navigator.of(context).popUntil((r) => r.isFirst); web.loadRequest(Uri.parse(startUrl)); },
        outside: (to) => _openOutside(Uri.parse(to)),
      );
      FoodNative.open(context, nav);
    });
  }

  bool _isOurs(Uri u) => u.host == ourHost || (alsoHosts.isNotEmpty && alsoHosts.split(',').contains(u.host)) || u.host.endsWith('openstreetmap.org') || u.host == 'unpkg.com' || u.host.endsWith('googleapis.com') || u.host.endsWith('gstatic.com') || u.host.endsWith('google.com');

  Future<void> _openOutside(Uri u) async {
    // update dop1 (owner, 26 Dec 2026): "Open ZarRide Driver App" opens the driver app when installed, otherwise downloads it
    if (u.scheme == 'zarridedriver' && u.host == 'open') {
      bool ok = false;
      try { ok = await launchUrl(Uri(scheme: 'zarridedriver', host: 'open', queryParameters: {'to': 'apply'}), mode: LaunchMode.externalApplication); } catch (_) {}
      final dl = Uri.tryParse(u.queryParameters['dl'] ?? '');
      if (!ok && dl != null && dl.scheme == 'https' && dl.host == 'github.com' && dl.path.startsWith('/zarrasha24-ai/zardrive/releases/download/') && dl.path.endsWith('.apk')) {
        ok = await launchUrl(dl, mode: LaunchMode.externalApplication);
      }
      if (!ok && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open the ZarRide Driver App')));
      return;
    }
    if (!await launchUrl(u, mode: LaunchMode.externalApplication)) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open this link')));
    }
  }

  @override
  void initState() {
    super.initState();
    // update 506: Speak and the gate voice directions use the microphone: the page asks, the app asks Android, then lets the page use it
    web = WebViewController(onPermissionRequest: (req) async {
      // update 662 (owner: only location and notifications): the page is never given the microphone or camera
      await req.deny();
    })
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(gmapOn ? Colors.transparent : Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        // show the page as soon as it can be used, not after every map tile has arrived
        onProgress: (p) {
          if (p >= 60 && loading && mounted) setState(() { loading = false; });
        },
        onPageStarted: (_) { bridge?.pageStarted(); },
        onPageFinished: (url) {
          final pu = Uri.tryParse(url);
          if (pu != null && pu.host == ourHost) _mainOk = true;   // update aps3
          if (loading && mounted) setState(() { loading = false; });
          _foodNative(url);   // owner, 6 Dec 2026: beta app shows the food Home in Flutter (stage 2)
          _pushToPage();   // update 446: the page sends the push token to the server once signed in
        },
        onWebResourceError: (e) {
          // update aps3: only a real connection failure counts (no answer, no connection, time-out, secure connection failed)
          final real = const [WebResourceErrorType.hostLookup, WebResourceErrorType.connect, WebResourceErrorType.timeout, WebResourceErrorType.failedSslHandshake, WebResourceErrorType.io].contains(e.errorType);
          if ((e.isForMainFrame ?? false) && mounted) _mainFailed(e.url ?? startUrl, hard: real);
        },
        // update aps1: a server error on the main page (e.g. 502/503/520–526 from the server or Cloudflare) also switches to the backup
        onHttpError: (e) {
          final code = e.response?.statusCode ?? 0;
          final u = e.request?.uri;
          if (code >= 500 && u != null && u.host == ourHost && u.path == Uri.parse(startUrl).path) _mainFailed(u.toString());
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
      // update 662 (owner, 6 Dec 2026: "strictly no access to gallery"): the app never opens the gallery or files —
      // update apl4 (owner, 26 Dec 2026): except a car owner's papers on the Vehicle Marketplace page, through Android's own photo picker
      // (one photo the owner chooses, or a photo he takes now). The app still has no gallery, files or camera permission.
      p.setOnShowFileSelector((params) async {
        final cur = await web.currentUrl() ?? '';
        if (!cur.contains('/vehicles/')) return <String>[];
        try {
          final x = await ImagePicker().pickImage(source: params.isCaptureEnabled ? ImageSource.camera : ImageSource.gallery, imageQuality: 85, maxWidth: 2000, maxHeight: 2000);
          return x == null ? <String>[] : <String>[Uri.file(x.path).toString()];
        } catch (_) {
          return <String>[];
        }
      });
      p.setGeolocationPermissionsPromptCallbacks(
        onShowPrompt: (request) async {
          final s = await Permission.locationWhenInUse.request();
          return GeolocationPermissionsResponse(allow: s.isGranted, retain: s.isGranted);
        },
      );
    }
    if (gmapOn) {
      final b = bridge = GBridge(web, () => context);
      web.addJavaScriptChannel('ZRNative', onMessageReceived: (m) { if (m.message.startsWith('{"cmd":"ctrip"')) { _cTrip(m.message); return; } b.onMessage(m.message); });   // update ctv1
      web.addJavaScriptChannel('ZRCTrip1', onMessageReceived: (_) {});   // update ctv1: tells the page this app draws the ride screens itself
      // tells the page from the very start that the app draws Google's map underneath (version 2)
      web.addJavaScriptChannel('ZRGMap2', onMessageReceived: (_) {});
    }
    // fingerprint / face unlock: the page's Settings switch talks to the app here
    web.addJavaScriptChannel('ZRBio', onMessageReceived: (m) => _bioMsg(m.message));
    // update 507: Speak — one tap, the phone's own voice listening (Google), the words go back to the page
    web.addJavaScriptChannel('ZRSpeak', onMessageReceived: (m) => _speak(m.message));
    // native food stage 3: Current Location on the order form asks the page (the same location permission the website uses)
    web.addJavaScriptChannel('ZRFoodLoc', onMessageReceived: (m) { final c = _locWait; _locWait = null; if (c != null && !c.isCompleted) c.complete(m.message); });
    FoodApi.locate = () async {
      final c = _locWait = Completer<String>();
      try {
        await web.runJavaScript("navigator.geolocation.getCurrentPosition(function(p){ZRFoodLoc.postMessage(p.coords.latitude+','+p.coords.longitude)},function(){ZRFoodLoc.postMessage('no')},{enableHighAccuracy:true,timeout:15000,maximumAge:60000})");
        final v = await c.future.timeout(const Duration(seconds: 20), onTimeout: () => 'no');
        final p = v.split(',');
        if (p.length != 2) return null;
        final lat = double.tryParse(p[0]), lng = double.tryParse(p[1]);
        return lat == null || lng == null ? null : (lat, lng);
      } catch (_) {
        return null;
      }
    };
    WidgetsBinding.instance.addObserver(this);
    bio.load().then((_) { if (mounted) bio.unlock(appTitle); });
    _start();
    // one question at a time (owner, 30 Nov 2026: the rider app never asked for notifications): Android shows only one
    // permission box at once, so location is asked first and the notification question right after it
    Permission.locationWhenInUse.request().whenComplete(() => Push.start((_) => _pushToPage()));   // update 446: Firebase push
  }

  // open the app at once; the location question is asked at the same time, not before.
  // With Google's map the page is told (ZRGMap/2 in the browser name) that the app draws the map underneath.
  // ZarRideApp/1 in the browser name tells the booking page it is already inside the app (no "Get the App", no app-open hop).
  // A venue poster, group or car link opened from Android Chrome arrives as zarride://open?v=… and opens that booking page here.
  Future<void> _start() async {
    try {
      final ua = await web.getUserAgent();
      await web.setUserAgent('${ua ?? ''}${gmapOn ? ' ZRGMap/2' : ''} ZarRideApp/1 ZRDrvOpen/1${_appVer.isEmpty ? '' : ' ZRAppVer/$_appVer${_buildNo.isEmpty ? '' : '+$_buildNo'}'}'.trim());   // update c048: version and build for the Menu   // update dop1: the page may use zarridedriver://open
    } catch (_) {}
    Uri first = Uri.parse(startUrl);
    try {
      final l = await _links.getInitialLink();
      final t = l == null ? null : _deepTarget(l);
      if (t != null) first = t;
    } catch (_) {}
    _linkSub = _links.uriLinkStream.listen((l) {
      final t = _deepTarget(l);
      if (t != null) web.loadRequest(t);
    }, onError: (_) {});
    await web.loadRequest(first);
  }

  final AppLinks _links = AppLinks();
  StreamSubscription<Uri>? _linkSub;

  // only zarride://open with one known, checked value; anything else is ignored
  Uri? _deepTarget(Uri l) {
    if (l.scheme != 'zarride' || l.host != 'open') return null;
    final q = l.queryParameters;
    final base = startUrl.endsWith('rides/') ? '${startUrl.substring(0, startUrl.length - 'rides/'.length)}ride/' : null;
    if (base == null) return null;
    final v = q['v'] ?? '', r = q['r'] ?? '', g = q['g'] ?? '';
    if (RegExp(r'^[A-Za-z0-9-]{1,20}$').hasMatch(v)) return Uri.parse(base).replace(queryParameters: {'v': v});
    if (RegExp(r'^\d+\.[a-f0-9]{40}$').hasMatch(r)) return Uri.parse(base).replace(queryParameters: {'r': r});
    if (RegExp(r'^[a-f0-9]{40}$').hasMatch(g)) return Uri.parse(base).replace(queryParameters: {'g': g});
    return null;
  }

  // update 446: hand the push token to the page (only token characters ever go into the script)
  void _pushToPage() {
    final t = Push.token;
    if (t == null || !RegExp(r'^[A-Za-z0-9:_\-]{20,255}$').hasMatch(t)) return;
    web.runJavaScript("window.zrPushToken && window.zrPushToken('$t')").catchError((_) {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused) bio.paused();
    if (s == AppLifecycleState.resumed) { bio.resumed(); if (bio.locked.value) bio.unlock(appTitle); }
  }

  // update ctv1 (owner, 30 Dec 2026: "similar customers app"): the page hands an ordinary ride to the phone's own ride screens and
  // gets the result back on window.zrCTrip(act, data)
  bool _cOpen = false;
  Future<void> _cTrip(String raw) async {
    if (_cOpen || !mounted) return;
    Map<String, dynamic> j; try { j = Map<String, dynamic>.from(jsonDecode(raw) as Map); } catch (_) { return; }
    _cOpen = true; String? sent;
    Future<void> back(String act, [Object? data]) async { sent = act; try { await web.runJavaScript('window.zrCTrip && zrCTrip(${jsonEncode(act)}, ${jsonEncode(data)})'); } catch (_) {} }
    void perf(String k, int ms, String x) { web.runJavaScript('window.zrCTripPerf && zrCTripPerf(${jsonEncode(k)}, $ms, ${jsonEncode(x)})').catchError((_) {}); }
    try {
      await Navigator.of(context).push(PageRouteBuilder(transitionDuration: Duration.zero, reverseTransitionDuration: Duration.zero, pageBuilder: (_, __, ___) => CTripScreen(start: j, toPage: back, perf: perf)));
    } finally { _cOpen = false; if (sent == null) { try { await web.runJavaScript("window.zrCTrip && zrCTrip('web', null)"); } catch (_) {} } }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSub?.cancel();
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
        body: SafeArea(
          child: Stack(children: [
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
                    onPressed: () { setState(() { offline = false; loading = true; }); _onBackup = false; web.loadRequest(Uri.parse(startUrl)); },   // update aps1: try admin.zarrasha.com again first
                    child: const Text('Try again'),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
