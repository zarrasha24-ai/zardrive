// Update 446 (30 Nov 2026): Firebase push for ZarRide (project zarride). New ride requests and ride news ring the phone even when the app is closed.
// The app id comes from the build (FB_APP_ID), the client key from the GitHub secret FIREBASE_API_KEY; with either missing, push is simply off.
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

const String fbApiKey = String.fromEnvironment('FB_API_KEY');
const String fbAppId = String.fromEnvironment('FB_APP_ID');
const String fbSender = String.fromEnvironment('FB_SENDER', defaultValue: '540277230178');
const String fbProject = String.fromEnvironment('FB_PROJECT', defaultValue: 'zarride');

class Push {
  static String? token;
  static bool get on => fbApiKey.isNotEmpty && fbAppId.isNotEmpty;

  /// Starts Firebase, asks once for the notification permission and reports the device token (and every new one).
  static Future<void> start(void Function(String) onToken) async {
    if (!on) return;
    try {
      await Firebase.initializeApp(options: const FirebaseOptions(apiKey: fbApiKey, appId: fbAppId, messagingSenderId: fbSender, projectId: fbProject));
      final m = FirebaseMessaging.instance;
      await m.requestPermission(alert: true, sound: true, badge: true);
      final t = await m.getToken();
      if (t != null) { token = t; onToken(t); }
      m.onTokenRefresh.listen((t) { token = t; onToken(t); });
    } catch (_) {
      // push is optional: the app works without it
    }
  }
}
