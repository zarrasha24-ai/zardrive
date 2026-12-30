// ZarRide Driver App for iPhone (owner, 30 Dec 2026: "create driver app for apple"): the iPhone version of the Android phone parts
// (food/android/FoodKit.kt + MainActivity.kt "zr/food" channel). Same calls, same server addresses, same behaviour where the iPhone allows it:
// location shared only while Online or carrying an order (also with the phone locked), phone status for the rider page, push address,
// one fresh GPS reading for the trip screens, screen kept on during a trip. This text is appended to Runner/AppDelegate.swift by
// tools/ios_driver.py, so the file needs no Xcode project change.

import Flutter
import UIKit
import CoreLocation
import Network
import UserNotifications

/// Small saved settings (same names as the Android Store).
enum ZrStore {
    static let d = UserDefaults.standard
    static var token: String { d.string(forKey: "zr.token") ?? "" }
    static var active: Bool { d.bool(forKey: "zr.active") }
    static var carrying: Bool { d.bool(forKey: "zr.carrying") }
    static var base: String { d.string(forKey: "zr.base") ?? "https://admin.zarrasha.com/beta" }
    static var push: Bool { d.bool(forKey: "zr.push") }
    static var sleepOn: Bool { d.bool(forKey: "zr.sleepOn") }
    static var fg: Bool { d.object(forKey: "zr.fg") == nil ? true : d.bool(forKey: "zr.fg") }
    static var idle: Bool { d.bool(forKey: "zr.idle") }
    static var awake: Bool { fg && !idle }
    static var locStd: Bool { d.bool(forKey: "zr.locStd") }
    static var lastSent: Double { d.double(forKey: "zr.lastSent") }
    static func set(_ k: String, _ v: Any?) { d.set(v, forKey: "zr." + k) }
    static func clear() { d.removeObject(forKey: "zr.token"); set("active", false); set("carrying", false) }
    /// Accept / Open Order pressed on a ringing alert: kept 90 seconds, the rider page acts once (Android AlertAct)
    static var alertAct: String {
        let v = d.string(forKey: "zr.alertAct") ?? ""
        let at = Double(v.split(separator: ":").last ?? "0") ?? 0
        return !v.isEmpty && Date().timeIntervalSince1970 * 1000 - at < 90_000 ? v : ""
    }
    static func setAlertAct(_ kind: String, _ id: String) {
        guard ["accept", "open", "res", "sos"].contains(kind), id.range(of: "^[0-9]{1,12}$", options: .regularExpression) != nil else { return }
        set("alertAct", "\(kind):\(id):\(Int64(Date().timeIntervalSince1970 * 1000))")
    }
}

/// Plain form POST to the Zarrasha API (same calls as Android Net.post). Returns the HTTP code, -1 when there is no connection.
enum ZrNet {
    static func post(_ path: String, _ fields: [String: String], done: ((Int) -> Void)? = nil) {
        guard let url = URL(string: ZrStore.base + "/api/v1" + path) else { done?(-1); return }
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue("en", forHTTPHeaderField: "X-localization")
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._*")
        r.httpBody = fields.map { ($0.key.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") + "=" + ($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") }
            .joined(separator: "&").data(using: .utf8)
        // a send that starts while the app is going to the background still finishes
        var bg = UIBackgroundTaskIdentifier.invalid
        bg = UIApplication.shared.beginBackgroundTask { UIApplication.shared.endBackgroundTask(bg); bg = .invalid }
        URLSession.shared.dataTask(with: r) { _, resp, _ in
            done?((resp as? HTTPURLResponse)?.statusCode ?? -1)
            if bg != .invalid { UIApplication.shared.endBackgroundTask(bg) }
        }.resume()
    }
}

/// Location points that could not be sent (no internet): kept (up to 720, about 4 hours) and sent together later (Android Trail).
enum ZrTrail {
    static var pts: [String] { get { ZrStore.d.stringArray(forKey: "zr.trail") ?? [] } set { ZrStore.d.set(Array(newValue.suffix(720)), forKey: "zr.trail") } }
    static func add(_ l: CLLocation) { pts.append(String(format: "%.6f,%.6f,%d", l.coordinate.latitude, l.coordinate.longitude, Int(l.timestamp.timeIntervalSince1970))) }
    static var busy = false
    static func flush(_ tok: String) {
        if busy || pts.isEmpty { return }
        busy = true
        let b = Array(pts.prefix(120))
        ZrNet.post("/zr-rider/track-batch", ["token": tok, "points": b.joined(separator: ";")]) { code in
            DispatchQueue.main.async {
                busy = false
                if (200..<300).contains(code) || code == 422 { pts = Array(pts.dropFirst(b.count)); if !pts.isEmpty { flush(tok) } }
            }
        }
    }
}

/// What the phone allows right now (rider page reads it as ZRNative.status() / device()).
enum ZrPhone {
    static var net = true
    static let monitor: NWPathMonitor = { let m = NWPathMonitor(); m.pathUpdateHandler = { net = $0.status == .satisfied }; m.start(queue: .global()); return m }()
    static var notifications = false
    static func refreshNotifications() {
        UNUserNotificationCenter.current().getNotificationSettings { s in notifications = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional }
    }
    static var auth: CLAuthorizationStatus { CLLocationManager().authorizationStatus }
    static var location: Bool { auth == .authorizedAlways || auth == .authorizedWhenInUse }
    static var precise: Bool { CLLocationManager().accuracyAuthorization == .fullAccuracy }
    static var background: Bool { auth == .authorizedAlways }
    static var gps: Bool { CLLocationManager.locationServicesEnabled() }
    static func charge() -> (Int, Bool) {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let lv = UIDevice.current.batteryLevel
        let st = UIDevice.current.batteryState
        return (lv < 0 ? 100 : Int((lv * 100).rounded()), st == .charging || st == .full)
    }
    /// battery saver: below 20 % and not charging, or the iPhone's Low Power Mode
    static var saver: Bool { let (p, ch) = charge(); return (p < 20 && !ch) || ProcessInfo.processInfo.isLowPowerModeEnabled }
    static var version: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "" }
    static func json() -> String {
        _ = monitor; refreshNotifications()
        let (pct, ch) = charge()
        let ok = notifications && precise && background && gps
        let o: [String: Any] = ["native": 1, "flutter": 1, "ios": 1, "version": version, "notifications": notifications, "location": location, "precise": precise,
                                "background": background, "gps": gps, "battery": !ProcessInfo.processInfo.isLowPowerModeEnabled, "internet": net, "push": ZrStore.push,
                                "ok": ok, "charge": pct, "charging": ch, "saver": saver, "act": ZrStore.alertAct]
        return String(data: try! JSONSerialization.data(withJSONObject: o), encoding: .utf8) ?? "{}"
    }
    static func device() -> String {
        var sys = utsname(); uname(&sys)
        let model = withUnsafeBytes(of: &sys.machine) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
        let o: [String: Any] = ["make": "Apple", "brand": "Apple", "model": model, "os": "iOS", "os_version": UIDevice.current.systemVersion,
                                "app": "native", "shell": "flutter", "app_version": version]
        return String(data: try! JSONSerialization.data(withJSONObject: o), encoding: .utf8) ?? "{}"
    }
}

/// Location while Online or carrying an order, also with the phone locked (Android LocationService). The iPhone shows its blue
/// location pill while this runs. Modes and send gaps follow Android: car 7 s, carrying 20 s (sent together once a minute), online 60 s,
/// battery saver / standing still 2 min, Sleep Mode about 4 min ("still here").
final class ZrLocation: NSObject, CLLocationManagerDelegate {
    static let shared = ZrLocation()
    private let m = CLLocationManager()
    private var running = false
    private var mode = ""
    private var last: CLLocation?
    private var sentAt: CLLocation?
    private var anchor: CLLocation?
    private var still = 0
    private var beat: Timer?
    private var lastPhone = 0.0, lastSig = ""
    private var fixReply: ((String) -> Void)?

    override init() { super.init(); m.delegate = self; m.pausesLocationUpdatesAutomatically = false; m.activityType = .automotiveNavigation }

    /// start or stop to match the rider's state (Android LocationService.sync)
    func sync() {
        let want = !ZrStore.token.isEmpty && (ZrStore.active || ZrStore.carrying) && ZrPhone.location
        if want && !running { start() } else if !want && running { stop() } else if want { request() }
    }
    func refresh() { if running { request() } else { sync() } }

    private func start() {
        running = true; mode = ""
        if ZrPhone.background { m.allowsBackgroundLocationUpdates = true; m.showsBackgroundLocationIndicator = true }
        request()
        m.startUpdatingLocation()
        beat?.invalidate()
        beat = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.tick() }
    }
    private func stop() {
        running = false
        m.stopUpdatingLocation()
        m.allowsBackgroundLocationUpdates = false
        beat?.invalidate(); beat = nil
    }

    private func request() {
        let carrying = ZrStore.carrying
        let saver = !carrying && ZrPhone.saver
        let std = !carrying && !saver && ZrStore.locStd
        let sleeping = !carrying && !std && ZrStore.sleepOn && !ZrStore.awake
        let nm = carrying ? "carry" : sleeping ? "sleep" : saver ? "saver" : std ? "std" : still >= 3 ? "still" : "online"
        if nm == mode { return }
        mode = nm
        if carrying { still = 0 }
        switch nm {
        case "std", "carry": m.desiredAccuracy = kCLLocationAccuracyBest; m.distanceFilter = kCLDistanceFilterNone
        case "online": m.desiredAccuracy = kCLLocationAccuracyNearestTenMeters; m.distanceFilter = 10
        case "sleep": m.desiredAccuracy = kCLLocationAccuracyHundredMeters; m.distanceFilter = 150
        default: m.desiredAccuracy = kCLLocationAccuracyHundredMeters; m.distanceFilter = 50
        }
    }

    /// minimum time between two sends in each mode
    private var gap: Double { switch mode { case "std": return 7; case "carry": return 55; case "sleep": return 230; case "saver", "still": return 115; default: return 55 } }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        if let r = fixReply { fixReply = nil; r(fixJson(l)) }
        guard running else { return }
        last = l
        if let a = anchor, a.distance(from: l) < 30 { still += 1 } else { anchor = l; still = 0 }
        if mode == "carry" && Date().timeIntervalSince1970 - ZrStore.lastSent < gap { ZrTrail.add(l) }   // kept, sent together once a minute
        if Date().timeIntervalSince1970 - ZrStore.lastSent >= gap { send(l) }
        let wantStill = !ZrStore.carrying && still >= 3
        if wantStill != (mode == "still") { request() }
    }

    private func tick() {
        guard running else { return }
        if let l = last, Date().timeIntervalSince1970 - ZrStore.lastSent > gap { send(l) }
        request()
    }

    private func send(_ l: CLLocation) {
        let tok = ZrStore.token
        if tok.isEmpty { sync(); return }
        if ZrStore.sleepOn, mode == "sleep", let a = sentAt, a.distance(from: l) < 150, Date().timeIntervalSince1970 - ZrStore.lastSent < 230 { return }
        sentAt = l
        ZrStore.set("lastSent", Date().timeIntervalSince1970)
        ZrNet.post("/delivery-man/record-location-data", ["token": tok, "latitude": String(format: "%.6f", l.coordinate.latitude),
                                                         "longitude": String(format: "%.6f", l.coordinate.longitude), "location": "", "m": mode]) { code in
            DispatchQueue.main.async {
                if code == 401 { ZrStore.clear(); self.sync() }
                else if code < 0 || code >= 500 { ZrTrail.add(l) }
                else if (200..<300).contains(code) && !ZrTrail.pts.isEmpty { ZrTrail.flush(tok) }
            }
        }
        let mock: Bool = { if #available(iOS 15.0, *) { return l.sourceInformation?.isSimulatedBySoftware ?? false }; return false }()
        let sig = "\(ZrPhone.gps)|\(ZrPhone.net)|\(ZrStore.carrying)"
        if mock || sig != lastSig || Date().timeIntervalSince1970 - lastPhone > 600 { phone(mock) }
    }

    private func phone(_ mock: Bool) {
        let tok = ZrStore.token; if tok.isEmpty { return }
        lastPhone = Date().timeIntervalSince1970; lastSig = "\(ZrPhone.gps)|\(ZrPhone.net)|\(ZrStore.carrying)"
        ZrNet.post("/zr-rider/phone", ["token": tok, "gps": ZrPhone.gps ? "1" : "0", "net": ZrPhone.net ? "1" : "0", "mock": mock ? "1" : "0", "carrying": ZrStore.carrying ? "1" : "0"])
    }

    // ---- one fresh reading for the trip screens (Android "fix"), with the fake-location flag
    private func fixJson(_ l: CLLocation) -> String {
        let mock: Bool = { if #available(iOS 15.0, *) { return l.sourceInformation?.isSimulatedBySoftware ?? false }; return false }()
        return String(format: "{\"lat\":%.7f,\"lng\":%.7f,\"acc\":%.1f,\"mock\":%@,\"age\":%d}", l.coordinate.latitude, l.coordinate.longitude,
                      l.horizontalAccuracy, mock ? "true" : "false", Int(-l.timestamp.timeIntervalSinceNow))
    }
    func fix(_ reply: @escaping (String) -> Void) {
        if !ZrPhone.location { reply("{\"err\":\"perm\"}"); return }
        if let l = last, -l.timestamp.timeIntervalSinceNow < 10, l.horizontalAccuracy < 50 { reply(fixJson(l)); return }
        fixReply = reply
        if !running { m.desiredAccuracy = kCLLocationAccuracyBest }
        m.requestLocation()
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in if let r = self?.fixReply { self?.fixReply = nil; r("{\"err\":\"none\"}") } }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let r = fixReply { fixReply = nil; r("{\"err\":\"fail\"}") }
    }

    // ---- Setup: location "While Using" first, then "Always" (the iPhone asks in two steps)
    func askAlways() {
        switch m.authorizationStatus {
        case .notDetermined: m.requestWhenInUseAuthorization()
        case .authorizedWhenInUse: m.requestAlwaysAuthorization()
        case .denied, .restricted: if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
        default: break
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse && askingAlways { askingAlways = false; manager.requestAlwaysAuthorization() }
        if running && ZrPhone.background { m.allowsBackgroundLocationUpdates = true; m.showsBackgroundLocationIndicator = true }
        sync()
        ZrFood.shared?.tellPage()
    }
    var askingAlways = false
}

/// The "zr/food" channel (same methods as Android MainActivity.configureFlutterEngine).
final class ZrFood: NSObject, FlutterPlugin {
    static var shared: ZrFood?
    var channel: FlutterMethodChannel?

    static func register(with registrar: FlutterPluginRegistrar) {
        let c = FlutterMethodChannel(name: "zr/food", binaryMessenger: registrar.messenger())
        let me = ZrFood(); me.channel = c; shared = me
        registrar.addMethodCallDelegate(me, channel: c)
        registrar.addApplicationDelegate(me)
        _ = ZrPhone.monitor
        ZrPhone.refreshNotifications()
        UNUserNotificationCenter.current().setNotificationCategories([ZrRing.category])
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            ZrStore.set("fg", true); ZrStore.set("idle", false); UIScreen.main.brightness = me.brightWas ?? UIScreen.main.brightness
            ZrLocation.shared.sync(); ZrPhone.refreshNotifications()
            me.channel?.invokeMethod("resumed", arguments: nil)
            UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            ZrStore.set("fg", false); ZrLocation.shared.refresh()
        }
        // the rider was Online when the app was closed: carry on sharing as soon as the iPhone starts the app again
        ZrLocation.shared.sync()
    }

    func tellPage() { channel?.invokeMethod("resumed", arguments: nil) }

    // alerts: a button on a ringing alert (Accept / Open Order / Skip) or a tap on it; other plugins (Firebase) still get it too
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) -> Bool {
        ZrRing.answered(response); return false
    }
    var brightWas: CGFloat?

    func handle(_ call: FlutterMethodCall, result res: @escaping FlutterResult) {
        let a = call.arguments as? [String: Any] ?? [:]
        func i(_ k: String) -> Int { (a[k] as? Int) ?? Int("\(a[k] ?? 0)") ?? 0 }
        switch call.method {
        case "init":
            ZrStore.set("base", (a["base"] as? String) ?? ZrStore.base); ZrStore.set("push", (a["push"] as? Bool) ?? false)
            ZrLocation.shared.sync(); res(nil)
        case "session":
            let t = (a["token"] as? String) ?? ""
            let changed = ZrStore.token != t || ZrStore.active != (i("active") == 1) || ZrStore.carrying != (i("carrying") == 1)
            ZrStore.set("token", t); ZrStore.set("active", i("active") == 1); ZrStore.set("carrying", i("carrying") == 1)
            if changed { ZrLocation.shared.sync() }
            res(nil)
        case "logout": ZrStore.clear(); ZrLocation.shared.sync(); res(nil)
        case "status": res(ZrPhone.json())
        case "device": res(ZrPhone.device())
        case "setup":   // Setup: location (While Using, then Always) and notifications, one question at a time
            ZrLocation.shared.askingAlways = true; ZrLocation.shared.askAlways()
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in ZrPhone.refreshNotifications() }
            res(nil)
        case "phoneCheck":   // the iPhone keeps these switches in Settings › ZarRide Driver App
            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            res(nil)
        case "secure": res(nil)   // the iPhone has no screenshot block for apps
        case "openUrl":
            if let u = URL(string: (a["url"] as? String) ?? ""), u.scheme == "https", u.host == "admin.zarrasha.com" { UIApplication.shared.open(u); res(1) } else { res(0) }
        case "pushToken":
            let push = (a["push"] as? String) ?? "", tok = ZrStore.token, key = tok + "|" + push
            if !tok.isEmpty && !push.isEmpty && ZrStore.d.string(forKey: "zr.pushSent") != key {
                ZrNet.post("/zr-rider/push-token", ["token": tok, "push_token": push, "device": "ios-native"]) { code in if (200..<300).contains(code) { ZrStore.set("pushSent", key) } }
            }
            res(nil)
        case "sleep": ZrStore.set("sleepOn", i("on") == 1); ZrStore.set("freezeOk", i("freeze") == 1); ZrLocation.shared.refresh(); res(nil)
        case "idle":
            let on = i("on") == 1 && ZrStore.sleepOn
            ZrStore.set("idle", on); ZrLocation.shared.refresh()
            if on { brightWas = UIScreen.main.brightness; UIScreen.main.brightness = 0.02 } else if let b = brightWas { UIScreen.main.brightness = b; brightWas = nil }
            res(nil)
        case "keepOn": UIApplication.shared.isIdleTimerDisabled = i("on") == 1; res(nil)   // screen stays on during a ZarRide trip
        case "locMode": ZrStore.set("locStd", i("std") == 1); ZrLocation.shared.refresh(); res(nil)
        case "fix": ZrLocation.shared.fix { s in DispatchQueue.main.async { res(s) } }
        case "stopRing": UNUserNotificationCenter.current().removeAllDeliveredNotifications(); res(nil)
        case "background": res(nil)   // the iPhone has no "move to back"; Online duty carries on in the background anyway
        case "restart":
            // the iPhone does not let an app restart itself: the downloaded update is used the next time the app is opened
            res(nil)
            let al = UIAlertController(title: "Update Ready", message: "Close The App (Swipe It Up) And Open It Again To Use The Update.", preferredStyle: .alert)
            al.addAction(UIAlertAction(title: "OK", style: .default))
            UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first?.present(al, animated: true)
        default: res(FlutterMethodNotImplemented)
        }
    }
}

/// New orders and ride requests: Zarrasha ring sound and Accept / Open / Skip on the alert (the server sends the iPhone a visible alert
/// with sound "zr_ring.caf" and category "zr_ring"). The button pressed is kept 90 seconds for the rider page, like Android AlertAct.
enum ZrRing {
    static let category = UNNotificationCategory(identifier: "zr_ring", actions: [
        UNNotificationAction(identifier: "accept", title: "Accept", options: [.foreground]),
        UNNotificationAction(identifier: "open", title: "Open Order", options: [.foreground]),
        UNNotificationAction(identifier: "skip", title: "Skip", options: [.destructive]),
    ], intentIdentifiers: [], options: [])
    static func answered(_ r: UNNotificationResponse) {
        let d = r.notification.request.content.userInfo
        let trip = "\(d["trip"] ?? "")", res = "\(d["res"] ?? "")", sos = "\(d["sos_id"] ?? "")", type = "\(d["type"] ?? "")"
        switch r.actionIdentifier {
        case "accept": ZrStore.setAlertAct("accept", trip)
        case "open": if type == "reserve_new" && !res.isEmpty { ZrStore.setAlertAct("res", res) } else { ZrStore.setAlertAct("open", trip) }
        case UNNotificationDefaultActionIdentifier:
            if type == "sos" { ZrStore.setAlertAct("sos", sos) } else if type == "reserve_new" { ZrStore.setAlertAct("res", res) } else if !trip.isEmpty { ZrStore.setAlertAct("open", trip) }
        default: break
        }
        ZrFood.shared?.tellPage()
    }
}
