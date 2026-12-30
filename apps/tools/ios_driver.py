"""Run on the Mac build after `flutter create --platforms ios` (owner, 30 Dec 2026: ZarRide Driver App for iPhone).
Sets the app name, id and icon, the iPhone permission texts and background modes, adds the iPhone phone parts (food/ios/ZrFood.swift)
and the Zarrasha ring to the Xcode project, registers the "zr/food" channel and switches on the permission_handler parts we use."""
import os, re, sys, plistlib, pathlib, subprocess, json
root = pathlib.Path(__file__).resolve().parent.parent
proj = root / 'driver'
ios = proj / 'ios'
name = sys.argv[1] if len(sys.argv) > 1 else 'ZarRide Driver'
bundle = sys.argv[2] if len(sys.argv) > 2 else 'com.zarrasha.rider.app'

# 1. Info.plist: name, permission texts (Title Case, as the owner asks for all screen text), background location and alerts
pl = ios / 'Runner/Info.plist'
d = plistlib.loads(pl.read_bytes())
d['CFBundleDisplayName'] = name
d['CFBundleName'] = name
d['NSLocationWhenInUseUsageDescription'] = 'ZarRide Driver App Uses Your Location To Send You Orders And Rides Near You And To Show Customers Where You Are On A Trip.'
d['NSLocationAlwaysAndWhenInUseUsageDescription'] = ('ZarRide Driver App Shares Your Location Only During Duty Time, While You Are Online Or Carrying An Order, '
    'Also When The Phone Is Locked, So You Get Orders And Rides Near You. It Is Never Collected After You Go Offline.')
d['NSMicrophoneUsageDescription'] = 'The Microphone Is Used For SOS Recordings And For Saying Accept Or Skip To A Ride Request.'
d['NSSpeechRecognitionUsageDescription'] = 'Your Spoken Accept Or Skip Is Turned Into Text On The Phone To Answer A Ride Request.'
d['NSCameraUsageDescription'] = 'The Camera Is Used To Photograph Your Papers, Bills And Delivery Proof.'
d['NSPhotoLibraryUsageDescription'] = 'Choose A Photo Of Your Papers, Bills Or Delivery Proof.'
d['NSFaceIDUsageDescription'] = 'Face ID Unlocks The ZarRide Driver App.'
d['UIBackgroundModes'] = ['location', 'remote-notification', 'fetch']
d['LSApplicationQueriesSchemes'] = ['tel', 'https', 'whatsapp', 'comgooglemaps']
d['CADisableMinimumFrameDurationOnPhone'] = True
d['ITSAppUsesNonExemptEncryption'] = False
d['UIRequiresFullScreen'] = True
d['UISupportedInterfaceOrientations'] = ['UIInterfaceOrientationPortrait']
d['CFBundleURLTypes'] = [{'CFBundleURLName': bundle, 'CFBundleURLSchemes': ['zarridedriver']}]   # update dop1: opened from the customer app
d['FirebaseAppDelegateProxyEnabled'] = True
pl.write_bytes(plistlib.dumps(d))
print('Info.plist set')

# 2. AppDelegate: register the "zr/food" channel next to the plugins; Google map key when the build has one
ad = ios / 'Runner/AppDelegate.swift'
s = ad.read_text()
m = re.search(r'GeneratedPluginRegistrant\.register\(with: ([^)]+)\)', s)
assert m, 'no GeneratedPluginRegistrant line'
reg = m.group(1)
s = s.replace(m.group(0), m.group(0) + f'\n    ZrFood.register(with: {reg}.registrar(forPlugin: "ZrFood")!)', 1)
gkey = os.environ.get('GOOGLE_MAPS_IOS_KEY', '').strip()
if gkey:
    s = s.replace('import Flutter', 'import Flutter\nimport GoogleMaps', 1)
    s = s.replace(m.group(0), f'GMSServices.provideAPIKey("{gkey}")\n    ' + m.group(0), 1)
ad.write_text(s)
print(s)

# 3. App icon from the owner's own driver icon (food/ios/icon-1024.png)
icon = proj / 'food/ios/icon-1024.png'
ic = ios / 'Runner/Assets.xcassets/AppIcon.appiconset'
cj = json.loads((ic / 'Contents.json').read_text())
for im in cj['images']:
    if 'filename' not in im: continue
    px = int(round(float(im['size'].split('x')[0]) * int(im.get('scale', '1x').rstrip('x'))))
    subprocess.run(['sips', '-z', str(px), str(px), str(icon), '--out', str(ic / im['filename'])], check=True, capture_output=True)
print('icon set')

# 4. Bundle id + the Swift file and ring sound in the Runner target (xcodeproj comes with CocoaPods)
pbx = ios / 'Runner.xcodeproj/project.pbxproj'
t = pbx.read_text()
t = re.sub(r'PRODUCT_BUNDLE_IDENTIFIER = com\.zarrasha\.[A-Za-z0-9_.]+;', f'PRODUCT_BUNDLE_IDENTIFIER = {bundle};', t)
t = t.replace('PRODUCT_BUNDLE_IDENTIFIER = ' + bundle + '.RunnerTests;', 'PRODUCT_BUNDLE_IDENTIFIER = ' + bundle + '.tests;')
pbx.write_text(t)
for f in ['ZrFood.swift', 'zr_ring.caf']:
    (ios / 'Runner' / f).write_bytes((proj / 'food/ios' / f).read_bytes())
rb = '''
require 'xcodeproj'
p = Xcodeproj::Project.open('Runner.xcodeproj')
t = p.targets.find { |x| x.name == 'Runner' }
g = p.main_group.find_subpath('Runner', false)
t.add_file_references([g.new_reference('ZrFood.swift')])
t.add_resources([g.new_reference('zr_ring.caf')])
t.build_configurations.each { |c| c.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0' }
p.save
puts 'xcode project updated'
'''
subprocess.run(['ruby', '-e', rb], cwd=ios, check=True)
