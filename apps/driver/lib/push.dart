// Update 446 (30 Nov 2026): Firebase push for ZarRide (project zarride). New ride requests and ride news ring the phone even when the app is closed.
// The app id comes from the build (FB_APP_ID), the client key from the GitHub secret FIREBASE_API_KEY; with either missing, push is simply off.
// Update 581 (owner, 4 Dec 2026: still no ring, no notification): no rider phone ever received a push address. Firebase is now started only
// once (no "duplicate app" stop), the push address is asked again up to 5 times (every 20 seconds) when Google does not answer, and the last
// problem is kept in Push.err so the rider page can report it (the admin sees why a phone cannot ring).
// Update 591 (owner, 4 Dec 2026: publish): the phone reported FIS_AUTH_ERROR (Google refused the key). The live Zarrasha Rider build now
// takes its key from the Firebase project zarrasha (zarrasha-a6e5c), the project the app is registered in (owner updated FIREBASE_FOOD_API_KEY).
// A new key cannot go out as a Shorebird patch (the patch must keep the release key), so this is a full new APK (install once).
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

const String fbApiKey = String.fromEnvironment('FB_API_KEY');
const String fbAppId = String.fromEnvironment('FB_APP_ID');
const String fbSender = String.fromEnvironment('FB_SENDER', defaultValue: '540277230178');
const String fbProject = String.fromEnvironment('FB_PROJECT', defaultValue: 'zarride');

class Push {
  static String? token;
  static String err = '';
  static String perm = '';
  static bool _busy = false;
  static bool get on => fbApiKey.isNotEmpty && fbAppId.isNotEmpty;

  /// Starts Firebase, asks once for the notification permission and reports the device token (and every new one).
  static Future<void> start(void Function(String) onToken) async {
    if (!on) { err = 'push off in this build'; return; }
    if (_busy || token != null) { if (token != null) onToken(token!); return; }
    _busy = true;
    for (var i = 0; i < 6 && token == null; i++) {
      try {
        if (Firebase.apps.isEmpty) {
          await Firebase.initializeApp(options: const FirebaseOptions(apiKey: fbApiKey, appId: fbAppId, messagingSenderId: fbSender, projectId: fbProject));
        }
        final m = FirebaseMessaging.instance;
        if (i == 0) {
          try { perm = (await m.requestPermission(alert: true, sound: true, badge: true)).authorizationStatus.name; } catch (e) { perm = 'error'; }
          m.onTokenRefresh.listen((t) { token = t; err = ''; onToken(t); });
        }
        final t = await m.getToken().timeout(const Duration(seconds: 25));
        if (t != null && t.isNotEmpty) { token = t; err = ''; onToken(t); break; }
        err = 'no address from Google';
      } catch (e) {
        err = e.toString().replaceAll(RegExp(r'\s+'), ' ');
        if (err.length > 180) err = err.substring(0, 180);
      }
      await Future.delayed(const Duration(seconds: 20));
    }
    _busy = false;
  }
}
