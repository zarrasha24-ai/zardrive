"""Run in CI after `flutter create`: app name, permissions, link handling and launcher icons."""
import re, shutil, sys, pathlib
app = sys.argv[1]
root = pathlib.Path(__file__).resolve().parent.parent
proj = root / app
label = sys.argv[2] if len(sys.argv) > 2 and sys.argv[2] else ('ZarDrive' if app == 'passenger' else 'ZarDrive Driver')
app_id = sys.argv[3] if len(sys.argv) > 3 else ''
man = proj / 'android/app/src/main/AndroidManifest.xml'
s = man.read_text()
perms = ''.join(f'    <uses-permission android:name="android.permission.{p}"/>\n' for p in ['INTERNET', 'ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION'] + ['USE_BIOMETRIC', 'POST_NOTIFICATIONS'] + ['RECORD_AUDIO', 'MODIFY_AUDIO_SETTINGS'])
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
if kf and os.path.exists(kf) and os.path.getsize(kf) > 0:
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
# fingerprint / face unlock (local_auth) needs a FragmentActivity
for ma in (proj / 'android/app/src/main').rglob('MainActivity.*'):
    m = ma.read_text()
    m = m.replace('io.flutter.embedding.android.FlutterActivity', 'io.flutter.embedding.android.FlutterFragmentActivity')
    m = m.replace(': FlutterActivity()', ': FlutterFragmentActivity()').replace('extends FlutterActivity', 'extends FlutterFragmentActivity')
    ma.write_text(m)
    print('main activity:', ma.name, 'FlutterFragmentActivity' in m)
print('branded', app, '->', label, app_id)
