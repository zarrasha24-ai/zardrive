package __PKG__

// Zarrasha Rider (Flutter, owner 2 Dec 2026): the app screen. The Dart side runs the web screens, Google's map, fingerprint,
// voice and Shorebird; this channel ("zr/food") gives it the phone parts of the food rider app.

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var ch: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Channels.create(this)
        // owner (3 Dec 2026): status bar and phone button bar solid Zarrasha red with white icons, like the customer app (also when no Shorebird patch has arrived)
        try {
            val red = 0xFFC91312.toInt()
            window.statusBarColor = red; window.navigationBarColor = red
            if (android.os.Build.VERSION.SDK_INT >= 29) { window.isNavigationBarContrastEnforced = false; window.isStatusBarContrastEnforced = false }
            androidx.core.view.WindowCompat.getInsetsController(window, window.decorView).apply { isAppearanceLightStatusBars = false; isAppearanceLightNavigationBars = false }
        } catch (e: Throwable) {}
        if (!Store.setupDone(this)) startActivity(Intent(this, SetupActivity::class.java))
        overLock(intent)
    }

    // owner (4 Dec 2026): a new order or ride request shows over the locked screen (opened by the ringing alert); a normal open does not.
    override fun onNewIntent(intent: Intent) { super.onNewIntent(intent); setIntent(intent); overLock(intent) }

    // update 608 (owner, 5 Dec 2026: "when the app is opened the ring should stop"): opening the app stops the ring, except the moment the
    // ringing alert itself opens the app over the locked screen (that is not the rider opening it).
    private var alertOpen = false
    private fun stopRings(why: String) {
        RingPlayer.stop(this); RingPlayer.report(this, why)
        try {
            val nm = getSystemService(android.app.NotificationManager::class.java)
            if (android.os.Build.VERSION.SDK_INT >= 26) nm.activeNotifications.filter { it.notification.channelId == Channels.FOOD || it.notification.channelId == Channels.RIDES || it.notification.channelId == Channels.FOOD2 || it.notification.channelId == Channels.RIDES2 }.forEach { nm.cancel(it.tag, it.id) }
        } catch (e: Throwable) {}
    }

    private fun overLock(i: Intent?) {
        // update 611 (owner: "if the screen is locked"): Accept / Open Order on the alert also open over the locked screen, without unlocking first
        val on = (i?.getIntExtra("zr_alert", 0) ?: 0) == 1 || !(i?.getStringExtra("zr_act") ?: "").isEmpty()
        if (on) { alertOpen = true; i?.removeExtra("zr_alert") }
        // update 610: Accept / Open Order pressed on the alert — stop the ring and let the rider page act on that request
        val act = i?.getStringExtra("zr_act") ?: ""
        if (act.isNotEmpty()) {
            AlertAct.set(this, act, i?.getStringExtra("zr_trip") ?: ""); i?.removeExtra("zr_act")
            stopRings("stopped by " + act + " on alert")
            try { ch?.invokeMethod("resumed", null) } catch (e: Exception) {}
        }
        try {
            if (android.os.Build.VERSION.SDK_INT >= 27) { setShowWhenLocked(on); setTurnScreenOn(on) }
            else {
                @Suppress("DEPRECATION")
                val f = WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
                if (on) window.addFlags(f) else window.clearFlags(f)
            }
        } catch (e: Throwable) {}
    }

    // Android 14 and newer: full-screen alerts need the rider's permission once (Settings › Full Screen Notifications). Asked once, then never again.
    private fun askFullScreen() {
        if (true) return   // update 613: the app no longer opens by itself, so it no longer asks for Full Screen Notifications
        try {
            if (android.os.Build.VERSION.SDK_INT >= 34) {
                val nm = getSystemService(android.app.NotificationManager::class.java)
                val pr = getSharedPreferences("zr", MODE_PRIVATE)
                // update 606/609: ask again while it is still off (at most every 10 minutes, owner: no order screen) — installing a new APK can switch it off again
                if (!nm.canUseFullScreenIntent() && System.currentTimeMillis() - pr.getLong("fsiAskedAt", 0L) > 600_000L && Store.setupDone(this)) {
                    pr.edit().putLong("fsiAskedAt", System.currentTimeMillis()).apply()
                    android.widget.Toast.makeText(this, "Please Turn On Full Screen Notifications For ZarRide Driver App So New Orders Open On Your Screen", android.widget.Toast.LENGTH_LONG).show()
                    startActivity(Intent(android.provider.Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:" + packageName)))
                }
            }
        } catch (e: Throwable) {}
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val c = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zr/food")
        ch = c
        c.setMethodCallHandler { call, res ->
            val a = this
            when (call.method) {
                "init" -> { Store.setBase(a, call.argument<String>("base") ?: Store.base(a), call.argument<Boolean>("push") ?: false); LocationService.sync(a); res.success(null) }
                "session" -> {
                    val t = call.argument<String>("token") ?: ""
                    val active = (call.argument<Int>("active") ?: 0) == 1
                    val carrying = (call.argument<Int>("carrying") ?: 0) == 1
                    val changed = Store.token(a) != t || Store.active(a) != active || Store.carrying(a) != carrying
                    Store.setSession(a, t, active, carrying)
                    if (changed) LocationService.sync(a)
                    res.success(null)
                }
                "logout" -> { Store.clear(a); LocationService.sync(a); res.success(null) }
                "status" -> res.success(Phone.json(a))
                "device" -> res.success(Phone.device(a))
                "phoneCheck" -> { startActivity(Intent(a, PhoneCheckActivity::class.java)); res.success(null) }
                "setup" -> { startActivity(Intent(a, SetupActivity::class.java)); res.success(null) }
                "secure" -> {
                    if ((call.argument<Int>("on") ?: 0) == 1) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE) else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    res.success(null)
                }
                "openUrl" -> {
                    val u = try { Uri.parse(call.argument<String>("url") ?: "") } catch (e: Exception) { null }
                    if (u != null && u.scheme == "https" && u.host == "admin.zarrasha.com") {
                        try { startActivity(Intent(Intent.ACTION_VIEW, u).addCategory(Intent.CATEGORY_BROWSABLE)); res.success(1) } catch (e: Exception) { res.success(0) }
                    } else res.success(0)
                }
                // order alerts: this phone's push address goes to Zarrasha once per login (same call as the Kotlin app)
                "pushToken" -> {
                    val push = call.argument<String>("push") ?: ""
                    val tok = Store.token(a)
                    val key = "$tok|$push"
                    val pr = getSharedPreferences("zr", MODE_PRIVATE)
                    if (tok.isNotEmpty() && push.isNotEmpty() && pr.getString("pushSent", "") != key) {
                        kotlin.concurrent.thread {
                            val code = Net.post(a, "/zr-rider/push-token", mapOf("token" to tok, "push_token" to push, "device" to "android-native"))
                            if (code in 200..299) pr.edit().putString("pushSent", key).apply()
                        }
                    }
                    res.success(null)
                }
                // owner (4 Dec 2026: "when I press Skip it is still ringing"): the rider answered in the app, so the ringing order and ride alerts stop
                // update 817: Sleep Mode on/off from admin (through the rider page); freeze = 0 while SOS is on
                "sleep" -> { Store.setSleep(a, (call.argument<Int>("on") ?: 0) == 1, (call.argument<Int>("freeze") ?: 1) == 1); LocationService.refresh(a); res.success(null) }
                // update 817: Screen Saver on (idle) → lowest brightness and Sleep Mode; a tap wakes (idle 0) → normal brightness
                "idle" -> {
                    val on = (call.argument<Int>("on") ?: 0) == 1 && Store.sleepOn(a)
                    Store.setIdle(a, on); LocationService.refresh(a)
                    try { val lp = window.attributes; lp.screenBrightness = if (on) 0.01f else WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE; window.attributes = lp } catch (e: Throwable) {}
                    res.success(null)
                }
                // update scr1 (owner 23 Dec 2026): during a ZarRide trip the screen stays on (the trip screen asks; off again when the trip ends)
                "keepOn" -> { val on = (call.argument<Int>("on") ?: 0) == 1; try { if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) } catch (e: Throwable) {}; res.success(null) }
                "carryMode" -> { Store.setCarryMs(a, ((call.argument<Int>("sec") ?: 20).toLong()) * 1000L); LocationService.refresh(a); res.success(null) }   // update vlt1: carrying location interval from Zarrasha
                "locMode" -> { Store.setLocStd(a, (call.argument<Int>("std") ?: 0) == 1); LocationService.refresh(a); res.success(null) }   // update lmd1: car = location every 7 s
                "follow" -> { follow = (call.argument<Int>("on") ?: 0) == 1; if (follow) { lastAsk = android.os.SystemClock.elapsedRealtime(); live(true) } else live(false); res.success(null) }   // update jrk3
                "fix" -> fix(res)   // update 836y: the phone's own GPS reading for the trip screens, with the fake-location flag
                "stopRing" -> { stopRings("stopped by answer"); res.success(null) }   // update 600 / 608
                "background" -> { moveTaskToBack(true); res.success(null) }   // back on the main screen: keep running (duty continues)
                // owner (3 Dec 2026): "Update Ready · Restart Now" — a fresh start applies the downloaded Shorebird patch; duty and location come back on open
                "restart" -> {
                    res.success(null)
                    try {
                        val li = packageManager.getLaunchIntentForPackage(packageName)
                        if (li != null && li.component != null) startActivity(Intent.makeRestartActivityTask(li.component))
                    } catch (e: Exception) {}
                    android.os.Handler(mainLooper).postDelayed({ Runtime.getRuntime().exit(0) }, 400)
                }
                else -> res.notImplemented()
            }
        }
    }

    // update 836y (owner, 14 Dec 2026: a rider's phone reported a place 40-60 km away): one fresh high-accuracy reading from Google's
    // location service, with whether it comes from a fake-location (mock) app. The trip screens do not use or save a fake reading.
    // update jrk3 (owner, 30 Dec 2026: "trip movement slow, jerks"): during a trip the GPS stays on and gives one reading a second, sent straight
    // to the map. Before, a new GPS request was started every second and each answer came late and unevenly. Only while the app is on the screen;
    // it stops by itself when the trip screen has not asked for 15 seconds, so nothing runs after a trip.
    private var follow = false
    private var liveOn = false
    private var shown = false
    private var lastAsk = 0L
    private var lastLoc: android.location.Location? = null
    private val liveCb = object : com.google.android.gms.location.LocationCallback() {
        override fun onLocationResult(r: com.google.android.gms.location.LocationResult) {
            val l = r.lastLocation ?: return
            lastLoc = l
            if (android.os.SystemClock.elapsedRealtime() - lastAsk > 15_000L) { live(false); return }
            val m = HashMap<String, Any?>()
            m["lat"] = l.latitude; m["lng"] = l.longitude; m["acc"] = l.accuracy.toDouble(); m["mock"] = isMock(l); m["age"] = ageMs(l).toInt()
            if (l.hasSpeed()) m["spd"] = l.speed.toDouble()
            if (l.hasBearing()) m["brg"] = l.bearing.toDouble()
            try { ch?.invokeMethod("pos", m) } catch (e: Exception) {}
        }
    }
    private fun ageMs(l: android.location.Location) = (android.os.SystemClock.elapsedRealtimeNanos() - l.elapsedRealtimeNanos) / 1_000_000L
    @Suppress("DEPRECATION")
    private fun isMock(l: android.location.Location) = if (android.os.Build.VERSION.SDK_INT >= 31) l.isMock else l.isFromMockProvider

    @android.annotation.SuppressLint("MissingPermission")
    private fun live(on: Boolean) {
        val want = on && follow && shown && Phone.location(this)
        if (want == liveOn) return
        try {
            val f = com.google.android.gms.location.LocationServices.getFusedLocationProviderClient(this)
            if (want) {
                f.requestLocationUpdates(com.google.android.gms.location.LocationRequest.Builder(com.google.android.gms.location.Priority.PRIORITY_HIGH_ACCURACY, 1_000L)
                    .setMinUpdateIntervalMillis(500L).setMaxUpdateDelayMillis(0L).setWaitForAccurateLocation(false).build(), liveCb, android.os.Looper.getMainLooper())
            } else { f.removeLocationUpdates(liveCb); lastLoc = null }
            liveOn = want
        } catch (e: Exception) { liveOn = false }
    }

    @android.annotation.SuppressLint("MissingPermission")
    private fun fix(res: MethodChannel.Result) {
        var done = false
        val reply = { s: String -> if (!done) { done = true; try { res.success(s) } catch (e: Exception) {} } }
        if (!Phone.location(this)) { reply("{\"err\":\"perm\"}"); return }
        lastAsk = android.os.SystemClock.elapsedRealtime()
        if (follow && !liveOn) live(true)
        val n = lastLoc   // update jrk3: during a trip the newest reading is already here
        if (liveOn && n != null && ageMs(n) < 2_500L) {
            reply(org.json.JSONObject().put("lat", n.latitude).put("lng", n.longitude).put("acc", n.accuracy.toDouble()).put("mock", isMock(n)).put("age", ageMs(n) / 1000).toString()); return
        }
        try {
            com.google.android.gms.location.LocationServices.getFusedLocationProviderClient(this)
                .getCurrentLocation(com.google.android.gms.location.Priority.PRIORITY_HIGH_ACCURACY, com.google.android.gms.tasks.CancellationTokenSource().token)
                .addOnSuccessListener { l ->
                    if (l == null) reply("{\"err\":\"none\"}")
                    else {
                        @Suppress("DEPRECATION") val mock = if (android.os.Build.VERSION.SDK_INT >= 31) l.isMock else l.isFromMockProvider
                        reply(org.json.JSONObject().put("lat", l.latitude).put("lng", l.longitude).put("acc", l.accuracy.toDouble())
                            .put("mock", mock).put("age", (System.currentTimeMillis() - l.time) / 1000).toString())
                    }
                }
                .addOnFailureListener { reply("{\"err\":\"fail\"}") }
        } catch (e: Exception) { reply("{\"err\":\"fail\"}") }
    }

    // update 614 (owner, 5 Dec 2026: "the screen does not lock while the app is open"): when the rider leaves the app or the screen goes off,
    // the app no longer shows over the lock screen, so the power button always locks the phone.
    // update 817 (owner, 12 Dec 2026: "put on sleep if no delivery, just wake up when order comes"): with Sleep Mode on, the web screens are
    // frozen while the app is off the screen (no timers, no page work at all); the phone's own order alert and ring do not need them.
    // Opening the app (or the ringing alert opening it) wakes them at once. pauseTimers() acts on every web view of the app.
    private var wv: android.webkit.WebView? = null
    private fun web(): android.webkit.WebView? = try { wv ?: android.webkit.WebView(this).also { wv = it } } catch (e: Throwable) { null }
    private var frozen = false

    override fun onPause() {
        super.onPause()
        shown = false; live(false)   // update jrk3: no trip GPS while the app is off the screen (the duty service has its own)
        Store.setFg(this, false); LocationService.refresh(this)
        if (Store.sleepOn(this) && Store.freezeOk(this) && Store.token(this).isNotEmpty()) { try { web()?.pauseTimers(); frozen = true } catch (e: Throwable) {} }
        try {
            if (android.os.Build.VERSION.SDK_INT >= 27) { setShowWhenLocked(false); setTurnScreenOn(false) }
            else { @Suppress("DEPRECATION") window.clearFlags(WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON) }
        } catch (e: Throwable) {}
    }

    override fun onDestroy() { try { wv?.resumeTimers(); wv?.destroy() } catch (e: Throwable) {}; wv = null; super.onDestroy() }

    override fun onResume() {
        super.onResume()
        shown = true; if (follow) { lastAsk = android.os.SystemClock.elapsedRealtime(); live(true) }   // update jrk3
        Store.setFg(this, true); Store.setIdle(this, false)
        try { val lp = window.attributes; if (lp.screenBrightness >= 0f) { lp.screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE; window.attributes = lp } } catch (e: Throwable) {}
        if (frozen) { try { web()?.resumeTimers() } catch (e: Throwable) {}; frozen = false }
        LocationService.sync(this)
        try { ch?.invokeMethod("resumed", null) } catch (e: Exception) {}
        if (alertOpen) alertOpen = false else if (RingPlayer.ringing()) stopRings("stopped by app open")   // update 608
        askFullScreen()
    }
}
