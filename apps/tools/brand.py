"""Run in CI after `flutter create`: app name, permissions, link handling and launcher icons."""
import re, shutil, sys, pathlib
app = sys.argv[1]
root = pathlib.Path(__file__).resolve().parent.parent
proj = root / app
label = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] else ('ZarDrive' if app == 'passenger' else 'ZarDrive Driver')
app_id = sys.argv[3] if len(sys.argv) > 3 else ''
man = proj / 'android/app/src/main/AndroidManifest.xml'
s = man.read_text()
perms = ''.join(f'    <uses-permission android:name="android.permission.{p}"/>\n' for p in ['INTERNET', 'ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION'] + ['USE_BIOMETRIC', 'POST_NOTIFICATIONS'] + ([] if app == 'passenger' else ['RECORD_AUDIO', 'MODIFY_AUDIO_SETTINGS']))
# update 662 (owner, 6 Dec 2026: "strictly no access to gallery or any other; allow location and notifications"): the customer app
# declares no microphone, camera, photos, files or contacts permission, even if a library would add one; location only while in use
if app == 'passenger':
    if 'xmlns:tools' not in s:
        s = s.replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
    deny = ['RECORD_AUDIO', 'MODIFY_AUDIO_SETTINGS', 'CAMERA', 'READ_EXTERNAL_STORAGE', 'WRITE_EXTERNAL_STORAGE', 'READ_MEDIA_IMAGES',
            'READ_MEDIA_VIDEO', 'READ_MEDIA_AUDIO', 'READ_MEDIA_VISUAL_USER_SELECTED', 'READ_CONTACTS', 'WRITE_CONTACTS', 'GET_ACCOUNTS',
            'ACCESS_BACKGROUND_LOCATION', 'READ_PHONE_STATE', 'READ_CALL_LOG', 'READ_SMS', 'RECEIVE_SMS']
    rm = ''.join(f'    <uses-permission android:name="android.permission.{p}" tools:node="remove"/>\n' for p in deny)
    s = re.sub(r'(<manifest[^>]*>\n)', lambda mm: mm.group(1) + rm, s, count=1)
if 'ACCESS_FINE_LOCATION' not in s:
    s = re.sub(r'(<manifest[^>]*>\n)', r'\1' + perms, s, count=1)
s = re.sub(r'android:label="[^"]*"', f'android:label="{label}"', s, count=1)
queries = ('<queries>\n        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent>\n'
           '        <intent><action android:name="android.intent.action.DIAL"/><data android:scheme="tel"/></intent>\n'
           '        <intent><action android:name="android.intent.action.VIEW"/><data android:scheme="tel"/></intent>\n'
           '        <intent><action android:name="android.speech.RecognitionService"/></intent>\n'
           '        <intent><action android:name="android.intent.action.TTS_SERVICE"/></intent>\n')
if '<queries>' in s:
    s = s.replace('<queries>', queries, 1)
else:
    s = s.replace('</manifest>', '    ' + queries + '    </queries>\n</manifest>')
# Google's native map (free inside the app): the key comes from the GitHub secret GOOGLE_MAPS_KEY, never from the code
import os
gkey = os.environ.get('GOOGLE_MAPS_KEY', '').strip()
if gkey and 'com.google.android.geo.API_KEY' not in s:
    s = s.replace('<application', '<application', 1)
    s = re.sub(r'(<application[^>]*>)', r'\1\n        <meta-data android:name="com.google.android.geo.API_KEY" android:value="' + gkey + '"/>', s, count=1)
# ZarRide customer apps: venue poster links (zarride://open?v=…) open the app; the booking page sends Android Chrome here
if app == 'passenger' and app_id and 'android:scheme="zarride"' not in s:
    s = re.sub(r'(<activity[^>]*MainActivity[^>]*>)', r'\1\n            <intent-filter>\n                <action android:name="android.intent.action.VIEW"/>\n                <category android:name="android.intent.category.DEFAULT"/>\n                <category android:name="android.intent.category.BROWSABLE"/>\n                <data android:scheme="zarride" android:host="open"/>\n            </intent-filter>', s, count=1, flags=re.S)
    print('zarride link:', 'android:scheme="zarride"' in s)
# update dop1 (owner, 26 Dec 2026): the customer app's "Open ZarRide Driver App" button opens this app (zarridedriver://open?to=apply)
if app == 'driver' and app_id and 'android:scheme="zarridedriver"' not in s:
    s = re.sub(r'(<activity[^>]*MainActivity[^>]*>)', r'\1\n            <intent-filter>\n                <action android:name="android.intent.action.VIEW"/>\n                <category android:name="android.intent.category.DEFAULT"/>\n                <category android:name="android.intent.category.BROWSABLE"/>\n                <data android:scheme="zarridedriver" android:host="open"/>\n            </intent-filter>', s, count=1, flags=re.S)
    print('zarridedriver link:', 'android:scheme="zarridedriver"' in s)
man.write_text(s)
res = proj / 'android/app/src/main/res'
for d in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']:
    src = root / 'branding' / app / f'ic_launcher-{d}.png'
    if src.exists():
        shutil.copy(src, res / f'mipmap-{d}' / 'ic_launcher.png')
# flutter create adds a sample test for a counter app we do not have
sample = proj / 'test' / 'widget_test.dart'
if sample.exists():
    sample.unlink()
# Android's release lint step crashes inside the build tools on some plugin sources; it checks nothing of ours
for name in ['build.gradle.kts', 'build.gradle']:
    g = proj / 'android' / name
    if g.exists():
        t = g.read_text()
        if 'lintVital' not in t:
            t += '\nsubprojects {\n    tasks.matching { it.name.contains("lintVital") }.configureEach { enabled = false }\n}\n'
            g.write_text(t)
        break
# a different application id lets the Zarrasha rides apps sit beside the ZarDrive apps on one phone
if app_id:
    for name in ['build.gradle.kts', 'build.gradle']:
        g = proj / 'android' / 'app' / name
        if g.exists():
            t = g.read_text()
            t = re.sub(r'applicationId\s*=\s*"[^"]+"', f'applicationId = "{app_id}"', t)
            t = re.sub(r'applicationId\s+"[^"]+"', f'applicationId "{app_id}"', t)
            g.write_text(t)
            break
# one fixed signing key for every build (owner, 30 Nov 2026): updates install over the old app and the Google map key keeps working.
# The key comes from the repo secrets (the build step writes it to ZR_KEY_FILE); with no key the build keeps the temporary key.
import os
kf = os.environ.get('ZR_KEY_FILE', '')
if kf and os.path.exists(kf) and os.path.getsize(kf) > 0 and os.environ.get('FOOD') != '1':
    g = proj / 'android' / 'app' / 'build.gradle.kts'
    if g.exists():
        t = g.read_text()
        if 'create("zarride")' not in t:
            block = ('    signingConfigs {\n        create("zarride") {\n            storeFile = file(System.getenv("ZR_KEY_FILE"))\n'
                     '            storePassword = System.getenv("ZR_KEY_PASS")\n            keyAlias = System.getenv("ZR_KEY_ALIAS") ?: "zarride"\n'
                     '            keyPassword = System.getenv("ZR_KEY_PASS")\n        }\n    }\n\n    buildTypes {')
            n = t.count('    buildTypes {')
            t = t.replace('    buildTypes {', block, 1).replace('signingConfigs.getByName("debug")', 'signingConfigs.getByName("zarride")')
            g.write_text(t)
            print('signing: fixed ZarRide key' if n == 1 and 'getByName("zarride")' in t else 'signing: COULD NOT SET (gradle file changed)')
    else:
        print('signing: COULD NOT SET (no build.gradle.kts)')
else:
    print('signing: temporary key (no ZARRIDE_KEYSTORE secret yet)')
# Zarrasha Rider (food rider app in Flutter, owner 2 Dec 2026): the food app's phone parts (location while on duty, Setup,
# Phone check, order alert channels, start after reboot) go into the Android project, and the app is signed with the same
# fixed TEST key as the Kotlin Zarrasha Rider app, so it installs over it (same app id) and the rider stays signed in.
if os.environ.get('FOOD') == '1' and app == 'driver':
    kt = next((proj / 'android/app/src/main').rglob('MainActivity.kt'), None)
    pkg = re.search(r'^package\s+([\w.]+)', kt.read_text(), re.M).group(1)
    kit = proj / 'food' / 'android'
    for f in ['FoodKit.kt', 'FoodScreens.kt', 'MainActivity.kt']:
        (kt.parent / f).write_text((kit / f).read_text().replace('__PKG__', pkg))
    (res / 'drawable').mkdir(parents=True, exist_ok=True)
    shutil.copy(kit / 'ic_stat.xml', res / 'drawable' / 'ic_stat.xml')
    (res / 'raw').mkdir(parents=True, exist_ok=True)   # update 601 (owner, 4 Dec 2026): our own ride and order ring, inside the app
    shutil.copy(kit / 'zr_ring.ogg', res / 'raw' / 'zr_ring.ogg')
    m = man.read_text()
    more = ['ACCESS_BACKGROUND_LOCATION', 'FOREGROUND_SERVICE', 'FOREGROUND_SERVICE_LOCATION', 'RECEIVE_BOOT_COMPLETED', 'REQUEST_IGNORE_BATTERY_OPTIMIZATIONS',
            'WAKE_LOCK', 'VIBRATE', 'CAMERA', 'USE_FULL_SCREEN_INTENT', 'ACCESS_NETWORK_STATE']
    add = ''.join(f'    <uses-permission android:name="android.permission.{q}"/>\n' for q in more if f'android.permission.{q}"' not in m)
    m = re.sub(r'(<manifest[^>]*>\n)', r'\1' + add, m, count=1)
    th = 'android:theme="@android:style/Theme.Material.Light.NoActionBar"'
    parts = ('        <service android:name=".LocationService" android:exported="false" android:foregroundServiceType="location"/>\n'
             '        <receiver android:name=".BootReceiver" android:exported="true"><intent-filter><action android:name="android.intent.action.BOOT_COMPLETED"/></intent-filter></receiver>\n'
             '        <receiver android:name=".RingAction" android:exported="false"/>\n'
             f'        <activity android:name=".SetupActivity" android:exported="false" {th}/>\n'
             f'        <activity android:name=".PhoneCheckActivity" android:exported="false" {th}/>\n')
    parts += '        <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id" android:value="orders"/>\n'   # order alerts ring loud
    # owner, 3 Dec 2026 (no ring): our push service shows data-only order alerts and rings for new orders / ride requests;
    # it replaces the Firebase plugin's own service (which shows nothing) and still hands every message to Flutter.
    parts += ('        <service android:name="io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService" tools:node="remove"/>\n'
              '        <service android:name=".ZrPushService" android:exported="false"><intent-filter><action android:name="com.google.firebase.MESSAGING_EVENT"/></intent-filter></service>\n')
    m = m.replace('</application>', parts + '    </application>', 1)
    if 'xmlns:tools=' not in m:
        m = m.replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
    man.write_text(m)
    g = proj / 'android' / 'app' / 'build.gradle.kts'
    t = g.read_text()
    if 'play-services-location' not in t:
        t += ('\ndependencies {\n    implementation("com.google.android.gms:play-services-location:21.3.0")\n'
              '    implementation("androidx.core:core-ktx:1.13.1")\n    implementation("androidx.activity:activity-ktx:1.9.3")\n'
              '    implementation("com.google.firebase:firebase-messaging:24.0.0")\n}\n')
    if 'create("food")' not in t:
        ks = (kit / 'test-debug.keystore').resolve()
        block = ('    signingConfigs {\n        create("food") {\n            storeFile = file("' + str(ks) + '")\n'
                 '            storePassword = "android"\n            keyAlias = "androiddebugkey"\n            keyPassword = "android"\n        }\n    }\n\n    buildTypes {')
        t = t.replace('    buildTypes {', block, 1).replace('signingConfigs.getByName("debug")', 'signingConfigs.getByName("food")')
    g.write_text(t)
    # open on the Zarrasha red at once (no white flash while Flutter starts)
    for lb in res.rglob('launch_background.xml'):
        x = lb.read_text()
        x = re.sub(r'<item android:drawable="[^"]*"\s*/>', '<item><color android:color="#FFC91312"/></item>', x, count=1)
        lb.write_text(x)
    print('food rider app:', pkg, 'signing food test key' if 'getByName("food")' in t else 'signing NOT SET', 'location kit added')
# fingerprint / face unlock (local_auth) needs a FragmentActivity
for ma in (proj / 'android/app/src/main').rglob('MainActivity.*'):
    m = ma.read_text()
    m = m.replace('io.flutter.embedding.android.FlutterActivity', 'io.flutter.embedding.android.FlutterFragmentActivity')
    m = m.replace(': FlutterActivity()', ': FlutterFragmentActivity()').replace('extends FlutterActivity', 'extends FlutterFragmentActivity')
    ma.write_text(m)
    print('main activity:', ma.name, 'FlutterFragmentActivity' in m)
print('branded', app, '->', label, app_id)
