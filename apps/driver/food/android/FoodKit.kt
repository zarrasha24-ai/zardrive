package __PKG__

// Zarrasha Rider (Flutter, owner 2 Dec 2026): the food rider app's phone parts, moved from the Kotlin app so all riders
// use one Flutter app with Google's map and Shorebird updates. Same behaviour as the Kotlin app: location shared only
// while online or carrying an order (also with the phone locked), order alert channels, phone status, start after reboot.
// New: battery saver — below 20 % battery (not charging) the waiting location is sent less often; never during a delivery.

import android.Manifest
import android.annotation.SuppressLint
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.BatteryManager
import android.os.Build
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import java.io.DataOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

object Channels {
    const val ORDERS = "orders"     // new orders / cancellations – loud
    const val ALERTS = "alerts"     // location off, setup problems – loud
    const val DUTY = "duty"         // the fixed "Online · sharing location" notice – silent
    // owner, 3 Dec 2026 (no ring on a locked screen): the server sends ride requests to "zr_requests" and food orders to "stackfood".
    // Without these channels Android put them in its quiet "Miscellaneous" channel. Now both ring with the phone's ringtone, vibrate hard and show on the lock screen.
    const val RIDES = "zr_requests"
    const val FOOD = "stackfood"
    // update 603 published to live by the owner (4 Dec 2026).
    // update 603 (owner, 4 Dec 2026: no ring, no notification when the app is closed): new ringing channels with the Zarrasha ring inside the app
    // (the phone's own ringtone file could not be played). Android keeps old channel settings, so these are new channels.
    const val RIDES2 = "zr_ring_rides"
    const val FOOD2 = "zr_ring_food"

    fun create(c: Context) {
        if (Build.VERSION.SDK_INT < 26) return
        val nm = c.getSystemService(NotificationManager::class.java)
        val alarm = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val attrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        nm.createNotificationChannel(NotificationChannel(ORDERS, "New orders", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "New orders and cancellations"
            setSound(alarm, attrs); enableVibration(true); vibrationPattern = longArrayOf(0, 600, 300, 600, 300, 600)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        })
        nm.createNotificationChannel(NotificationChannel(ALERTS, "Important alerts", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Location off and other problems that stop orders"; setSound(alarm, attrs); enableVibration(true)
        })
        val ring = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE) ?: alarm
        val ringAttrs = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
        val buzz = longArrayOf(0, 800, 400, 800, 400, 800, 400, 800, 400, 800)
        nm.createNotificationChannel(NotificationChannel(RIDES, "New Ride Requests", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "ZarRide requests: rings with your ringtone, also on a locked screen"
            setSound(ring, ringAttrs); enableVibration(true); vibrationPattern = buzz; enableLights(true)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        })
        nm.createNotificationChannel(NotificationChannel(FOOD, "New Food Orders", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Zarrasha food orders: rings with your ringtone, also on a locked screen"
            setSound(ring, ringAttrs); enableVibration(true); vibrationPattern = buzz; enableLights(true)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        })
        val zr = android.net.Uri.parse("android.resource://" + c.packageName + "/" + R.raw.zr_ring)
        nm.createNotificationChannel(NotificationChannel(RIDES2, "Ride Requests (Ring)", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "ZarRide requests ring with the Zarrasha ring, also on a locked screen"
            setSound(zr, ringAttrs); enableVibration(true); vibrationPattern = buzz; enableLights(true)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        })
        nm.createNotificationChannel(NotificationChannel(FOOD2, "Food Orders (Ring)", NotificationManager.IMPORTANCE_HIGH).apply {
            description = "Zarrasha food orders ring with the Zarrasha ring, also on a locked screen"
            setSound(zr, ringAttrs); enableVibration(true); vibrationPattern = buzz; enableLights(true)
            lockscreenVisibility = Notification.VISIBILITY_PUBLIC
        })
        nm.createNotificationChannel(NotificationChannel(DUTY, "On duty", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Shown while you are online and sharing location"; setShowBadge(false)
        })
    }
}

/** Small saved settings: login token (from the rider web app), online / carrying state, server address. */
object Store {
    private fun p(c: Context) = c.getSharedPreferences("zr", Context.MODE_PRIVATE)
    fun token(c: Context) = p(c).getString("token", "") ?: ""
    fun active(c: Context) = p(c).getBoolean("active", false)
    fun carrying(c: Context) = p(c).getBoolean("carrying", false)
    fun setupDone(c: Context) = p(c).getBoolean("setupDone", false)
    fun lastSent(c: Context) = p(c).getLong("lastSent", 0L)
    fun base(c: Context) = p(c).getString("base", "https://admin.zarrasha.com/beta") ?: "https://admin.zarrasha.com/beta"
    fun push(c: Context) = p(c).getBoolean("push", false)
    fun setBase(c: Context, b: String, push: Boolean) = p(c).edit().putString("base", b).putBoolean("push", push).apply()
    fun setSession(c: Context, token: String, active: Boolean, carrying: Boolean) =
        p(c).edit().putString("token", token).putBoolean("active", active).putBoolean("carrying", carrying).apply()
    fun clear(c: Context) = p(c).edit().remove("token").putBoolean("active", false).putBoolean("carrying", false).apply()
    fun setSetupDone(c: Context) = p(c).edit().putBoolean("setupDone", true).apply()
    fun setLastSent(c: Context, t: Long) = p(c).edit().putLong("lastSent", t).apply()
    // update 817 (owner, 12 Dec 2026: "put on sleep if no delivery, just wake up when order comes"): Sleep Mode is switched on from admin;
    // the page also says when the web screens must not be frozen (SOS on). fg = the app is on the screen.
    fun sleepOn(c: Context) = p(c).getBoolean("sleepOn", false)
    fun freezeOk(c: Context) = p(c).getBoolean("freezeOk", true)
    fun fg(c: Context) = p(c).getBoolean("fg", true)
    fun setSleep(c: Context, on: Boolean, freeze: Boolean) = p(c).edit().putBoolean("sleepOn", on).putBoolean("freezeOk", freeze).apply()
    fun setFg(c: Context, on: Boolean) = p(c).edit().putBoolean("fg", on).apply()
    // update 817 (owner: "put on sleep when open, then wake up means click on it"): the app is on the screen but untouched (Screen Saver on)
    fun idle(c: Context) = p(c).getBoolean("idle", false)
    fun setIdle(c: Context, on: Boolean) = p(c).edit().putBoolean("idle", on).apply()
    /** The rider is looking at the app: on the screen and not idle. */
    fun awake(c: Context) = fg(c) && !idle(c)
    // update lmd1 (owner 23 Dec 2026): car drivers send the location every 7 s while online (bikes and food keep the battery saver)
    fun locStd(c: Context) = p(c).getBoolean("locStd", false)
    fun setLocStd(c: Context, on: Boolean) = p(c).edit().putBoolean("locStd", on).apply()
    // update vlt1 (owner, 1 Jan 2027: "go very light"): how often a carrying rider's phone reads and sends the location, set by Zarrasha (default 20 s until the server says)
    fun carryMs(c: Context) = p(c).getLong("carryMs", 20_000L)
    fun setCarryMs(c: Context, ms: Long) = p(c).edit().putLong("carryMs", ms.coerceIn(10_000L, 300_000L)).apply()
}

/**
 * update 817 (owner, 12 Dec 2026: "tell me the exact decrease in battery consumption"): Battery Meter. While the rider is Online, every
 * minute the phone notes how much charge it used (Android's charge counter, in µAh, and the battery percent) and in which state it was:
 * screen off / app closed, app on the screen, or carrying an order. Charging time is left out. Once an hour the totals go to Zarrasha
 * (zr-rider/battery), with Sleep Mode on or off, so admin can compare the same phones before and after.
 */
object Meter {
    private fun p(c: Context) = c.getSharedPreferences("zr_meter", Context.MODE_PRIVATE)
    private val ST = listOf("off", "on", "carry")
    @Synchronized fun tick(c: Context, st: String) {
        val pr = p(c); val now = System.currentTimeMillis()
        val bm = c.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val uah = try { bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CHARGE_COUNTER) } catch (e: Exception) { 0 }
        val (pct, charging) = Phone.charge(c)
        val e = pr.edit()
        val pt = pr.getLong("t", 0L); val ps = pr.getString("st", "") ?: ""
        if (pt > 0 && !pr.getBoolean("ch", true) && !charging && now - pt in 1..900_000L && ps in ST) {
            e.putLong("ms_$ps", pr.getLong("ms_$ps", 0L) + (now - pt))
            val pu = pr.getInt("uah", 0)
            if (pu > 0 && uah in 1 until pu) e.putLong("ua_$ps", pr.getLong("ua_$ps", 0L) + (pu - uah))
            val pp = pr.getInt("pct", -1)
            if (pp in 0..100 && pct < pp) e.putInt("pc_$ps", pr.getInt("pc_$ps", 0) + (pp - pct))
        } else if (pt > 0 && (charging || pr.getBoolean("ch", false)) && now - pt in 1..900_000L && ps in ST) {
            // update mtr1 (owner, 21 Dec 2026 "go meter fix"): time on the charger is counted apart (not as use), so drivers who keep
            // the phone on a charger still send a report and admin sees how long phones were charging
            e.putLong("cg_$ps", pr.getLong("cg_$ps", 0L) + (now - pt))
        }
        if (pr.getLong("since", 0L) == 0L) e.putLong("since", now)
        e.putLong("t", now).putString("st", st).putInt("uah", uah).putInt("pct", pct).putBoolean("ch", charging).apply()
        if (now - pr.getLong("since", now) >= 3_600_000L) send(c, false)
    }
    /** Sends the totals (hourly, or when the rider goes offline). Kept for the next try if the phone has no internet, up to 6 hours. */
    fun send(c: Context, last: Boolean) {
        val pr = p(c); val tok = Store.token(c); if (tok.isEmpty()) return
        val ms = ST.sumOf { pr.getLong("ms_$it", 0L) + pr.getLong("cg_$it", 0L) }   // update mtr1: charging time counts toward sending
        if (ms < (if (last) 300_000L else 600_000L)) { if (System.currentTimeMillis() - pr.getLong("since", 0L) > 21_600_000L) reset(c); return }
        val f = mutableMapOf("token" to tok, "sleep" to (if (Store.sleepOn(c)) "1" else "0"), "model" to (Build.MANUFACTURER + " " + Build.MODEL).take(60),
            "app" to Phone.version(c), "since" to (pr.getLong("since", 0L) / 1000).toString(), "level" to Phone.charge(c).first.toString())
        for (s in ST) { f["sec_$s"] = (pr.getLong("ms_$s", 0L) / 1000).toString(); f["uah_$s"] = pr.getLong("ua_$s", 0L).toString(); f["pct_$s"] = pr.getInt("pc_$s", 0).toString(); f["chg_$s"] = (pr.getLong("cg_$s", 0L) / 1000).toString() }
        val snap = ST.associateWith { pr.getLong("ms_$it", 0L) + pr.getLong("cg_$it", 0L) }
        thread {
            val code = Net.post(c, "/zr-rider/battery", f)
            if (code in 200..299 || code == 422) synchronized(this) { if (ST.all { pr.getLong("ms_$it", 0L) + pr.getLong("cg_$it", 0L) == snap[it] }) reset(c) }
            else if (System.currentTimeMillis() - pr.getLong("since", 0L) > 21_600_000L) synchronized(this) { reset(c) }
        }
    }
    private fun reset(c: Context) { val e = p(c).edit(); for (s in ST) { e.remove("ms_$s"); e.remove("ua_$s"); e.remove("pc_$s"); e.remove("cg_$s") }; e.putLong("since", System.currentTimeMillis()).apply() }
}

/** What the phone allows right now (used by setup, phone check and the web app). */
object Phone {
    fun has(c: Context, perm: String) = ContextCompat.checkSelfPermission(c, perm) == PackageManager.PERMISSION_GRANTED
    fun notifications(c: Context) = NotificationManagerCompat.from(c).areNotificationsEnabled() && (Build.VERSION.SDK_INT < 33 || has(c, Manifest.permission.POST_NOTIFICATIONS))
    fun location(c: Context) = has(c, Manifest.permission.ACCESS_FINE_LOCATION) || has(c, Manifest.permission.ACCESS_COARSE_LOCATION)
    fun precise(c: Context) = has(c, Manifest.permission.ACCESS_FINE_LOCATION)
    fun background(c: Context) = Build.VERSION.SDK_INT < 29 || has(c, Manifest.permission.ACCESS_BACKGROUND_LOCATION)
    fun gps(c: Context): Boolean = LocationManagerCompat.isLocationEnabled(c.getSystemService(Context.LOCATION_SERVICE) as LocationManager)
    fun battery(c: Context): Boolean = Build.VERSION.SDK_INT < 23 || (c.getSystemService(Context.POWER_SERVICE) as PowerManager).isIgnoringBatteryOptimizations(c.packageName)
    fun internet(c: Context): Boolean {
        val cm = c.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val cap = cm.getNetworkCapabilities(cm.activeNetwork ?: return false) ?: return false
        return cap.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
    }
    /** Battery percent and charging (for the battery saver). */
    fun charge(c: Context): Pair<Int, Boolean> {
        val bm = c.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        val pct = try { bm.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) } catch (e: Exception) { 100 }
        val charging = if (Build.VERSION.SDK_INT >= 23) bm.isCharging else false
        return (if (pct in 0..100) pct else 100) to charging
    }
    /** Battery saver: below 20 % and not charging. */
    fun saver(c: Context): Boolean { val (p, ch) = charge(c); return p in 0..19 && !ch }
    fun version(c: Context): String = try { c.packageManager.getPackageInfo(c.packageName, 0).versionName ?: "" } catch (e: Exception) { "" }
    fun allGood(c: Context) = notifications(c) && precise(c) && background(c) && gps(c) && battery(c)
    fun json(c: Context): String {
        val (pct, ch) = charge(c)
        return "{\"native\":1,\"flutter\":1,\"version\":\"${version(c)}\",\"notifications\":${notifications(c)},\"location\":${location(c)}," +
            "\"precise\":${precise(c)},\"background\":${background(c)},\"gps\":${gps(c)},\"battery\":${battery(c)},\"internet\":${internet(c)}," +
            "\"push\":${push(c)},\"ok\":${allGood(c)},\"charge\":$pct,\"charging\":$ch,\"saver\":${saver(c)},\"act\":\"${AlertAct.get(c)}\"}"
    }
    private fun push(c: Context) = Store.push(c)
    fun device(c: Context): String {
        fun q(s: String?) = "\"" + (s ?: "").replace("\\", "").replace("\"", "") + "\""
        return "{\"make\":${q(Build.MANUFACTURER)},\"brand\":${q(Build.BRAND)},\"model\":${q(Build.MODEL)},\"os\":\"Android\",\"os_version\":${q(Build.VERSION.RELEASE)}," +
            "\"sdk\":${Build.VERSION.SDK_INT},\"app\":\"native\",\"shell\":\"flutter\",\"app_version\":${q(version(c))}}"
    }
}

/** Plain form POST to the Zarrasha API (same calls the rider web app makes). */
object Net {
    fun post(c: Context, path: String, fields: Map<String, String>): Int = try {
        val body = fields.entries.joinToString("&") { URLEncoder.encode(it.key, "UTF-8") + "=" + URLEncoder.encode(it.value, "UTF-8") }
        val con = URL(Store.base(c) + "/api/v1" + path).openConnection() as HttpURLConnection
        con.requestMethod = "POST"; con.connectTimeout = 15000; con.readTimeout = 15000; con.doOutput = true
        con.setRequestProperty("Content-Type", "application/x-www-form-urlencoded")
        con.setRequestProperty("Accept", "application/json"); con.setRequestProperty("X-localization", "en")
        DataOutputStream(con.outputStream).use { it.write(body.toByteArray()) }
        val code = con.responseCode
        try { (if (code < 400) con.inputStream else con.errorStream)?.close() } catch (e: Exception) {}
        con.disconnect(); code
    } catch (e: Exception) { -1 }
}

/**
 * update 679 (owner, 6 Dec 2026: "if the connection drops … once the server connection is restored, update the fallback track"): location points
 * the phone could not send (no internet, server not answering) are kept here – up to 720 points, about 4 hours of an order – with the time each was
 * taken, and sent together to zr-rider/track-batch as soon as a normal send works again. Oldest points are dropped first if the list is full.
 */
object Trail {
    private fun p(c: Context) = c.getSharedPreferences("zr_trail", Context.MODE_PRIVATE)
    private fun list(c: Context): MutableList<String> { val s = p(c).getString("pts", "") ?: ""; return if (s.isEmpty()) mutableListOf() else s.split(";").toMutableList() }
    private fun put(c: Context, l: List<String>) { p(c).edit().putString("pts", l.joinToString(";")).apply() }
    @Synchronized fun add(c: Context, lat: Double, lng: Double, timeMs: Long) {
        val l = list(c); l.add(String.format(Locale.US, "%.6f,%.6f,%d", lat, lng, timeMs / 1000))
        while (l.size > 720) l.removeAt(0)
        put(c, l)
    }
    @Synchronized fun size(c: Context) = list(c).size
    @Synchronized private fun first(c: Context, n: Int) = list(c).take(n)
    @Synchronized private fun drop(c: Context, n: Int) { val l = list(c); put(c, if (n >= l.size) emptyList() else l.drop(n)) }
    @Volatile private var busy = false
    fun flush(c: Context, tok: String) {
        if (busy) return; busy = true
        try {
            for (i in 0 until 10) {
                val b = first(c, 120); if (b.isEmpty()) return
                val code = Net.post(c, "/zr-rider/track-batch", mapOf("token" to tok, "points" to b.joinToString(";")))
                if (code in 200..299 || code == 422) drop(c, b.size) else return
            }
        } finally { busy = false }
    }
}

/**
 * Runs only while the rider is ONLINE (or carrying an order). Keeps a fixed notification and sends the phone's location to
 * Zarrasha – also when the screen is locked. Online: every 60 s (or after 50 m); battery saver: every 2 minutes (or 100 m).
 * Carrying an order: every 20 s, battery saver or not. Stops by itself when the rider goes offline or logs out.
 */
class LocationService : Service() {
    companion object {
        const val DUTY_ID = 7001
        const val GPS_OFF_ID = 7002
        @Volatile var me: LocationService? = null
        /** update 817: the app went to the background / came back, or Sleep Mode changed – pick the right location settings now. */
        fun refresh(c: Context) { val s = me; if (s != null) s.handler.post { s.request() } else sync(c) }
        fun sync(c: Context) {
            val want = Store.token(c).isNotEmpty() && (Store.active(c) || Store.carrying(c)) && Phone.location(c)
            val i = Intent(c, LocationService::class.java)
            try { if (want) ContextCompat.startForegroundService(c, i) else c.stopService(i) } catch (e: Exception) {}
        }
    }

    private val fused by lazy { LocationServices.getFusedLocationProviderClient(this) }
    private var mode: String? = null
    private var carryWas = 0L   // update vlt1
    private var lastFix: Location? = null
    // update 765 (owner, 12 Dec 2026: battery): standing still for 3 readings while waiting (not carrying) → GPS rests ("still": normal accuracy,
    // every 2 minutes, wakes after 50 m of movement); any movement or a carried order brings the normal settings back at once.
    private var anchor: Location? = null
    private var stillCount = 0
    private val cb = object : LocationCallback() { override fun onLocationResult(r: LocationResult) {
        val l = r.lastLocation ?: return; lastFix = l; send(l)
        val a = anchor
        if (a != null && a.distanceTo(l) < 30f) stillCount++ else { anchor = l; stillCount = 0 }
        val want = !Store.carrying(this@LocationService) && stillCount >= 3
        if (want != (mode == "still")) request()
    } }
    private val gpsWatch = object : BroadcastReceiver() { override fun onReceive(c: Context, i: Intent) { checkGps() } }
    private val powerWatch = object : BroadcastReceiver() { override fun onReceive(c: Context, i: Intent) { request() } }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        Channels.create(this)
        me = this
        ContextCompat.registerReceiver(this, gpsWatch, IntentFilter(LocationManager.PROVIDERS_CHANGED_ACTION), ContextCompat.RECEIVER_NOT_EXPORTED)
        ContextCompat.registerReceiver(this, powerWatch, IntentFilter().apply { addAction(Intent.ACTION_BATTERY_LOW); addAction(Intent.ACTION_BATTERY_OKAY); addAction(Intent.ACTION_POWER_CONNECTED); addAction(Intent.ACTION_POWER_DISCONNECTED) }, ContextCompat.RECEIVER_EXPORTED)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (Store.token(this).isEmpty() || !(Store.active(this) || Store.carrying(this)) || !Phone.location(this)) { stopSelf(); return START_NOT_STICKY }
        val type = if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION else 0
        try { ServiceCompat.startForeground(this, DUTY_ID, dutyNotice(), type) } catch (e: Exception) { stopSelf(); return START_NOT_STICKY }
        request(); checkGps()
        return START_STICKY
    }

    @SuppressLint("MissingPermission")
    private fun request() {
        val carrying = Store.carrying(this)
        val saver = !carrying && Phone.saver(this)
        val std = !carrying && !saver && Store.locStd(this)   // update lmd1: car, online – every 7 s, no sleep
        // update 817 Sleep Mode: Online, carrying nothing, app off the screen → GPS sleeps (Wi-Fi / mobile tower location every 3 minutes, wakes after 150 m)
        val sleeping = !carrying && !std && Store.sleepOn(this) && !Store.awake(this)
        val m = if (carrying) "carry" else if (sleeping) "sleep" else if (saver) "saver" else if (std) "std" else if (stillCount >= 3) "still" else "online"
        val cms = Store.carryMs(this)   // update vlt1
        if (mode == m && (m != "carry" || cms == carryWas)) return
        mode = m; carryWas = cms
        try { fused.removeLocationUpdates(cb) } catch (e: Exception) {}
        if (carrying) stillCount = 0
        val every = when (m) { "std" -> 7_000L; "carry" -> cms; "sleep" -> 180_000L; "saver", "still" -> 120_000L; else -> 60_000L }
        val req = LocationRequest.Builder(if (m == "saver" || m == "still" || m == "sleep") Priority.PRIORITY_BALANCED_POWER_ACCURACY else Priority.PRIORITY_HIGH_ACCURACY, every)
            .setMinUpdateIntervalMillis(when (m) { "std" -> 5_000L; "carry" -> cms / 2; "sleep" -> 120_000L; "saver", "still" -> 60_000L; else -> 30_000L })
            .setMinUpdateDistanceMeters(when (m) { "std", "carry", "online" -> 0f; "saver" -> 100f; "sleep" -> 150f; else -> 50f })   // online: readings arrive so standing still can be noticed
            .setMaxUpdateDelayMillis(every).build()
        try { fused.requestLocationUpdates(req, cb, Looper.getMainLooper()) } catch (e: SecurityException) { stopSelf() }
        handler.removeCallbacks(beat); handler.postDelayed(beat, 60_000L)
    }

    private val handler = android.os.Handler(Looper.getMainLooper())
    private val beat = object : Runnable {
        override fun run() {
            val l = lastFix
            val gap = if (mode == "carry") maxOf(55_000L, Store.carryMs(this@LocationService) - 5_000L) /* update vlt1 */ else if (mode == "sleep") 230_000L /* update stl1 (owner 23 Dec 2026: "still here"): every ~4 min (was ~10), so ZarRide never counts a still, waiting driver as lost */ else if (mode == "saver" || mode == "still") 115_000L else 55_000L
            if (l != null && System.currentTimeMillis() - Store.lastSent(this@LocationService) > gap) send(l, true)
            try { Meter.tick(this@LocationService, if (Store.carrying(this@LocationService)) "carry" else if (Store.awake(this@LocationService)) "on" else "off") } catch (e: Exception) {}
            handler.postDelayed(this, 60_000L)
        }
    }

    private var sentAt: Location? = null
    private fun send(l: Location, beat: Boolean = false) {
        val tok = Store.token(this)
        if (tok.isEmpty()) { stopSelf(); return }
        val now = System.currentTimeMillis()
        if (!beat && Store.sleepOn(this)) {
            // update 817: asleep – send only after a move of 150 m (the "still here" send, every ~4 minutes, comes from the beat)
            val a = sentAt
            if (mode == "sleep" && a != null && a.distanceTo(l) < 150f) return
        }
        // update 817 / bty2 (owner 24 Dec 2026, "go 3 and 4"): carrying – a reading every 20 s is kept and the readings go together once a
        // minute (one radio wake instead of three), now always, not only with Sleep Mode
        if (!beat && mode == "carry" && now - Store.lastSent(this) < maxOf(55_000L, Store.carryMs(this) - 5_000L)) {   // update vlt1: sent together every ~2 minutes when Zarrasha says so
        Trail.add(this, l.latitude, l.longitude, if (l.time > 0) l.time else now); return }
        sentAt = l
        Store.setLastSent(this, now)
        thread {
            val code = Net.post(this, "/delivery-man/record-location-data", mapOf("token" to tok, "latitude" to "%.6f".format(Locale.US, l.latitude),
                "longitude" to "%.6f".format(Locale.US, l.longitude), "location" to "", "m" to (mode ?: "")))   // update lmd1: the mode goes with the location
            if (code == 401) { Store.clear(this); stopSelf() }
            else if (code < 0 || code >= 500) Trail.add(this, l.latitude, l.longitude, if (l.time > 0) l.time else System.currentTimeMillis())   // update 679: keep it for later
            else if (code in 200..299 && Trail.size(this) > 0) Trail.flush(this, tok)   // update 679: connection is back – send the kept points
        }
        @Suppress("DEPRECATION")
        val mock = if (Build.VERSION.SDK_INT >= 31) l.isMock else l.isFromMockProvider
        // update bty2 (owner 24 Dec 2026, "go 3 and 4"): phone status only when GPS, internet or carrying changes, or every 10 minutes (was every minute)
        if (mock || phoneSig() != lastSig || System.currentTimeMillis() - lastPhone > 600_000L) phone(mock)
        try { NotificationManagerCompat.from(this).notify(DUTY_ID, dutyNotice()) } catch (e: SecurityException) {}
        request()
    }

    private var lastPhone = 0L
    private var lastSig = ""
    private fun phoneSig() = "${Phone.gps(this)}|${Phone.internet(this)}|${Store.carrying(this)}"
    private fun phone(mock: Boolean = false) {
        val tok = Store.token(this); if (tok.isEmpty()) return
        lastPhone = System.currentTimeMillis(); lastSig = phoneSig()
        val gps = Phone.gps(this); val net = Phone.internet(this)
        thread { Net.post(this, "/zr-rider/phone", mapOf("token" to tok, "gps" to (if (gps) "1" else "0"), "net" to (if (net) "1" else "0"),
            "mock" to (if (mock) "1" else "0"), "carrying" to (if (Store.carrying(this)) "1" else "0"))) }
    }

    private fun checkGps() {
        phone()
        val nm = NotificationManagerCompat.from(this)
        if (Phone.gps(this)) { nm.cancel(GPS_OFF_ID); return }
        val open = PendingIntent.getActivity(this, 2, Intent(android.provider.Settings.ACTION_LOCATION_SOURCE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE)
        val n = NotificationCompat.Builder(this, Channels.ALERTS).setSmallIcon(R.drawable.ic_stat).setColor(0xFFCE0E2D.toInt())
            .setContentTitle("📍 Location is OFF – orders paused").setContentText("Turn on your phone's location to keep getting orders.")
            .setStyle(NotificationCompat.BigTextStyle().bigText("Turn on your phone's location to keep getting orders."))
            .setPriority(NotificationCompat.PRIORITY_HIGH).setContentIntent(open).addAction(0, "Turn on", open).setAutoCancel(true).build()
        try { nm.notify(GPS_OFF_ID, n) } catch (e: SecurityException) {}
    }

    private fun dutyNotice(): Notification {
        val open = PendingIntent.getActivity(this, 1, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE)
        val last = Store.lastSent(this)
        val txt = (if (last > 0) "Sharing location · last sent " + SimpleDateFormat("h:mm a", Locale.US).format(Date(last)) else "Sharing your location with dispatch") +
            (if (mode == "saver") " · battery saver" else if (mode == "sleep") " · Sleep Mode, wakes for new orders" else "")
        return NotificationCompat.Builder(this, Channels.DUTY).setSmallIcon(R.drawable.ic_stat).setColor(0xFFCE0E2D.toInt())
            .setContentTitle(if (Store.carrying(this)) "ZarRide Driver App · On delivery" else "ZarRide Driver App · Online").setContentText(txt)
            .setOngoing(true).setOnlyAlertOnce(true).setContentIntent(open).setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE).build()
    }

    override fun onDestroy() {
        if (me === this) me = null
        try { Meter.send(this, true) } catch (e: Exception) {}   // update 817: rider went offline – send this part of the hour
        try { fused.removeLocationUpdates(cb) } catch (e: Exception) {}
        handler.removeCallbacks(beat)
        try { unregisterReceiver(gpsWatch) } catch (e: Exception) {}
        try { unregisterReceiver(powerWatch) } catch (e: Exception) {}
        NotificationManagerCompat.from(this).cancel(GPS_OFF_ID)
        super.onDestroy()
    }
}

/** After the phone restarts, start sharing again if the rider was online. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) { if (i.action == Intent.ACTION_BOOT_COMPLETED) LocationService.sync(c) }
}

/**
 * Owner, 3 Dec 2026 ("installed but no notification sound", "no ringing tone"): Zarrasha sends food orders to this app as
 * data-only messages (the Kotlin app showed them itself). This service takes the place of the Firebase plugin's own one,
 * hands every message to Flutter as before, and also shows it: new orders, offers and ride requests ring with the phone's
 * ringtone until opened (at most 30 seconds), also on a locked screen; other news uses the normal order sound.
 */
class ZrPushService : io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingService() {
    override fun onMessageReceived(m: com.google.firebase.messaging.RemoteMessage) {
        try { super.onMessageReceived(m) } catch (e: Exception) { }
        try { show(m) } catch (e: Exception) { RingPlayer.report(this, "show failed " + (e.javaClass.simpleName ?: "") + " " + (e.message ?: "").take(120)) }
    }

    private fun show(m: com.google.firebase.messaging.RemoteMessage) {
        val d = m.data
        // update 610 (owner, 5 Dec 2026: "still ringing after the order was cancelled"): the server says when a request is cancelled or taken;
        // the ring stops at once and the alert for that request is removed.
        if ((d["type"] ?: "") == "closed") {
            val k = d["trip"] ?: d["order_id"] ?: ""
            if (k.isNotEmpty()) NotificationManagerCompat.from(this).cancel(7000 + (k.hashCode() and 0xFFFF))
            RingPlayer.stop(this); RingPlayer.report(this, "stopped by request closed"); return
        }
        val title = (m.notification?.title ?: d["title"] ?: "").trim()
        val body = (m.notification?.body ?: d["body"] ?: "").trim()
        if (title.isEmpty() && body.isEmpty()) return
        if (Build.VERSION.SDK_INT >= 33 && !Phone.has(this, Manifest.permission.POST_NOTIFICATIONS)) return
        Channels.create(this)
        val type = d["type"] ?: ""
        // update 748 (owner, 7 Dec 2026: "no ringing and no screen notification" for a new Advance Booking): a new booking offer now rings and
        // pops up on the screen like a ride request, with Open Booking and Skip on the alert
        val resv = type == "reserve_new"
        val ride = type == "request" || type == "call" || resv   // ride requests, ZarRide calls and new Advance Bookings; other trip news uses the order sound
        val ring = ride || type in setOf("new", "offer", "test", "assigned", "open") ||
            Regex("new order|open order|new ride", RegexOption.IGNORE_CASE).containsMatchIn(title)
        // update 823 (owner, 12 Dec 2026: "SOS on sleep, wake on click; server sends"): SOS alerts from other riders use the loud Important Alerts channel
        val sos = type == "sos"
        if (ring) FreshFix.now(this)   // update lmd1 (owner 23 Dec 2026): a new request or order → one fresh GPS reading sent at once
        val channel = when { ride -> Channels.RIDES2; ring -> Channels.FOOD2; sos -> Channels.ALERTS; else -> Channels.ORDERS }   // update 603: Zarrasha ring channels
        val key = d["trip"] ?: d["order_id"] ?: d["res"]?.let { "res$it" } ?: title
        val id = 7000 + (key.hashCode() and 0xFFFF)
        val sosId = d["sos_id"] ?: ""
        // update 823: tapping an SOS alert opens the SOS screen (it wakes there)
        val open = PendingIntent.getActivity(this, id, Intent(this, MainActivity::class.java).apply { if (sos && Regex("^[0-9]{1,12}$").matches(sosId)) putExtra("zr_act", "sos").putExtra("zr_trip", sosId) }
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val b = NotificationCompat.Builder(this, channel).setSmallIcon(R.drawable.ic_stat).setColor(0xFFCE0E2D.toInt())
            .setContentTitle(title).setContentText(body).setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_MAX).setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCategory(if (ring) NotificationCompat.CATEGORY_CALL else NotificationCompat.CATEGORY_MESSAGE)
            .setAutoCancel(true).setContentIntent(open)
        if (Build.VERSION.SDK_INT < 26) {   // older phones: sound and vibration come from the notification itself
            b.setSound(RingtoneManager.getDefaultUri(if (ring) RingtoneManager.TYPE_RINGTONE else RingtoneManager.TYPE_NOTIFICATION))
                .setVibrate(longArrayOf(0, 800, 400, 800, 400, 800))
        }
        if (ring) {   // update 610 (owner: "order details on the screen like pick-up, drop, Skip and Accept"): buttons right on the alert
            val skip = PendingIntent.getBroadcast(this, id + 2, Intent(this, RingAction::class.java).putExtra("nid", id),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val trip = d["trip"] ?: ""
            fun act(kind: String, rq: Int) = PendingIntent.getActivity(this, id + rq, Intent(this, MainActivity::class.java)
                .putExtra("zr_act", kind).putExtra("zr_trip", trip).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            if (type == "request" && trip.isNotEmpty()) b.addAction(0, "Accept", act("accept", 3))
            // update 755 (owner: tapping the alert lands exactly on the booking): Open Booking and a tap on the alert open that Advance Booking
            val resId = d["res"] ?: ""
            val openRes = if (resv && resId.isNotEmpty()) PendingIntent.getActivity(this, id + 5, Intent(this, MainActivity::class.java)
                .putExtra("zr_act", "res").putExtra("zr_trip", resId).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT) else null
            if (openRes != null) b.setContentIntent(openRes)
            b.addAction(0, if (resv) "Open Booking" else "Open Order", openRes ?: if (trip.isNotEmpty()) act("open", 4) else open).addAction(0, "Skip", skip)
        }
        if (ring) b.setTimeoutAfter(120_000L)   // update 609 (owner: ring ok but no notification on the screen): the alert stays 2 minutes; the ring itself is 15 seconds (RingPlayer)
        // owner (4 Dec 2026: rings but nothing on the screen when the phone is locked): a ringing alert also opens the app over the locked
        // screen (full-screen alert, like a phone call), so the rider sees the order without unlocking first.
        // Published to live by the owner (4 Dec 2026).
        if (ring) {
            val full = PendingIntent.getActivity(this, id + 1, Intent(this, MainActivity::class.java).putExtra("zr_alert", 1)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            // update 613 (owner, 5 Dec 2026: "the app opens by itself; first the notification for 10 seconds, the app opens when I tap it"):
            // no full-screen opening any more — the alert lights the screen and shows on the lock screen with Accept / Open Order / Skip
            if (false) b.setFullScreenIntent(full, true)
        }
        val n = b.build()
        // update 609: no repeating alert sound (the app's own 15-second ring does the ringing), so the alert can stay on the screen
        if (ring) wake()
        NotificationManagerCompat.from(this).notify(id, n)
        // update 600 (owner, 4 Dec 2026: still no ring): the app itself now plays the phone's ringtone for a new order or ride request (up to 30 seconds,
        // stops on Skip / Accept), and tells the server what the phone did, so the admin can see why a phone stays silent.
        // update 603: the notification itself rings (Zarrasha ring channel) and pops up
        // update 605 (owner, 5 Dec 2026: notification arrives but no ring): the phone reported ring volume 15 but notification volume 2 — Samsung plays
        // the ring channel at the notification volume, so it was almost silent. The app now also plays the Zarrasha tone itself on the alarm volume
        // (looping, 30 seconds at most, stops on Accept / Skip / Open) whenever the ringer is on Normal. Silent and Vibrate phones only vibrate.
        if (ring) {
            val am = getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
            if (am.ringerMode == android.media.AudioManager.RINGER_MODE_NORMAL) RingPlayer.start(this)
        }
        RingPlayer.report(this, "got " + type + " ring " + ring + " " + RingPlayer.state(this, channel))
    }

    /** Lights the screen for a moment so a locked phone shows the alert. */
    @SuppressLint("WakelockTimeout")
    private fun wake() {
        try {
            @Suppress("DEPRECATION")
            val w = (getSystemService(Context.POWER_SERVICE) as PowerManager).newWakeLock(
                PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP, "zarrasha:alert")
            w.acquire(10_000L)
        } catch (e: Exception) { }
    }
}

// Update 600 published to live by the owner (4 Dec 2026).
/** Update 600: plays the phone's ringtone for a new order or ride request (30 seconds at most) and reports what the phone did (no personal data). */
object RingPlayer {
    // update 602 published to live by the owner (4 Dec 2026).
    // update 602 (owner, 4 Dec 2026: still no ring — the phone reported "ring true, ringer normal, ring volume 15"): the phone's own ringtone is a
    // music file this app may not read on Samsung, so Android played nothing. The app now plays its own Zarrasha ring (inside the app) on the
    // ring volume, looping for up to 30 seconds, and stops when the rider answers.
    private var mp: android.media.MediaPlayer? = null
    private var vib: android.os.Vibrator? = null
    private val h = android.os.Handler(Looper.getMainLooper())
    private val stopper = Runnable { stop(null) }
    // update 745 (owner "go 6", 7 Dec 2026): the phone reported "ring playing alarm vol 5/15" with the ring volume at 15/15, so the tone played at a
    // third of full loudness and was missed. While the Zarrasha tone rings, the alarm volume is raised to match the rider's ring volume, and put back after.
    private var alarmWas = -1
    private var amRef: android.media.AudioManager? = null
    fun start(c: Context) {
        h.post {
            try {
                // update 606: stop the previous ring right here. Before, stop() queued its own step after this one, so it silenced the new ring
                // a moment after it started (the phone reported "ring playing" but nothing was heard).
                stopNow()
                val p = android.media.MediaPlayer()
                // update 605: alarm volume (the notification volume is often set low, e.g. 2 of 15 on the owner's Samsung)
                p.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                p.setDataSource(c.applicationContext, android.net.Uri.parse("android.resource://" + c.packageName + "/" + R.raw.zr_ring))
                p.isLooping = true
                p.setOnErrorListener { _, w, x -> report(c, "ring player error $w $x"); true }
                p.prepare(); p.start(); mp = p
                @Suppress("DEPRECATION")
                val v = c.getSystemService(Context.VIBRATOR_SERVICE) as android.os.Vibrator
                if (Build.VERSION.SDK_INT >= 26) v.vibrate(android.os.VibrationEffect.createWaveform(longArrayOf(0, 800, 400), 0))
                else { @Suppress("DEPRECATION") v.vibrate(longArrayOf(0, 800, 400), 0) }
                vib = v
                h.removeCallbacks(stopper); h.postDelayed(stopper, 10_000L)   // update 610 (owner: ring only 10 seconds); was 15 (608)
                p.setVolume(1f, 1f)
                val am = c.getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                val A = android.media.AudioManager.STREAM_ALARM; val R0 = android.media.AudioManager.STREAM_RING
                val was = am.getStreamVolume(A); val aMax = am.getStreamMaxVolume(A)
                val want = Math.ceil(am.getStreamVolume(R0).toDouble() / Math.max(1, am.getStreamMaxVolume(R0)) * aMax).toInt().coerceIn(0, aMax)
                if (want > was) { try { am.setStreamVolume(A, want, 0); alarmWas = was; amRef = am } catch (e: Exception) { report(c, "alarm volume not raised " + e.javaClass.simpleName) } }
                report(c, "ring playing alarm vol " + am.getStreamVolume(A) + "/" + aMax + (if (alarmWas >= 0) " (raised from $was)" else ""))
            } catch (e: Exception) { report(c, "ring failed " + e.javaClass.simpleName + " " + (e.message ?: "").take(100)) }
        }
    }
    fun stop(c: Context?) { h.post { stopNow() } }
    fun ringing(): Boolean = mp != null   // update 608
    private fun stopNow() {
        try { mp?.stop() } catch (e: Exception) {}
        try { mp?.release() } catch (e: Exception) {}
        try { vib?.cancel() } catch (e: Exception) {}
        mp = null; vib = null; h.removeCallbacks(stopper)
        if (alarmWas >= 0) { try { amRef?.setStreamVolume(android.media.AudioManager.STREAM_ALARM, alarmWas, 0) } catch (e: Exception) {} }   // update 745: put the alarm volume back
        alarmWas = -1; amRef = null
    }
    fun state(c: Context, channel: String): String = try {
        val nm = c.getSystemService(NotificationManager::class.java)
        val am = c.getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
        val km = c.getSystemService(Context.KEYGUARD_SERVICE) as android.app.KeyguardManager
        val ch = if (Build.VERSION.SDK_INT >= 26) nm.getNotificationChannel(channel) else null
        "ch " + (ch?.importance ?: -1) + " snd " + (ch?.sound != null) + " on " + nm.areNotificationsEnabled() + " dnd " + nm.currentInterruptionFilter +
            " ringer " + am.ringerMode + " vol " + am.getStreamVolume(android.media.AudioManager.STREAM_RING) + "/" + am.getStreamVolume(android.media.AudioManager.STREAM_NOTIFICATION) +
            " alarm " + am.getStreamVolume(android.media.AudioManager.STREAM_ALARM) +
            " locked " + km.isKeyguardLocked + " fsi " + (if (Build.VERSION.SDK_INT >= 34) nm.canUseFullScreenIntent() else true)
    } catch (e: Exception) { "state failed" }
    fun report(c: Context, s: String) {
        thread { try { Net.post(c, "/zr-rider/notices?pd=" + URLEncoder.encode("push " + s, "UTF-8"), mapOf("x" to "1")) } catch (e: Exception) {} }
    }
}

/** Update 610: the Skip button on a ringing alert stops the ring and removes the alert (the request stays on the Hotspot). */
class RingAction : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        RingPlayer.stop(c); RingPlayer.report(c, "stopped by skip on alert")
        try { NotificationManagerCompat.from(c).cancel(i.getIntExtra("nid", 0)) } catch (e: Exception) {}
    }
}

/** Update 610: Accept or Open Order pressed on the alert. Kept for 90 seconds; the rider page reads it from the app status and acts once. */
object AlertAct {
    fun set(c: Context, kind: String, trip: String) {
        if (!Regex("^(accept|open|res|sos)$").matches(kind) || !Regex("^[0-9]{1,12}$").matches(trip)) return
        c.getSharedPreferences("zr", Context.MODE_PRIVATE).edit().putString("alertAct", kind + ":" + trip + ":" + System.currentTimeMillis()).apply()
    }
    fun get(c: Context): String {
        val v = c.getSharedPreferences("zr", Context.MODE_PRIVATE).getString("alertAct", "") ?: ""
        val at = v.substringAfterLast(":", "0").toLongOrNull() ?: 0L
        return if (v.isNotEmpty() && System.currentTimeMillis() - at < 90_000L) v else ""
    }
}


/** update lmd1 (owner 23 Dec 2026: "when trip sent then location should be fresh and sync"): when a ride request or order rings, the phone takes one
 *  fresh high-accuracy GPS reading and sends it at once, also from the battery saver, so the distance to the pick-up is right. At most every 15 s. */
object FreshFix {
    @Volatile private var at = 0L
    @SuppressLint("MissingPermission")
    fun now(c: Context) {
        val n = System.currentTimeMillis(); if (n - at < 15_000L) return; at = n
        val tok = Store.token(c); if (tok.isEmpty() || !Phone.location(c)) return
        try {
            LocationServices.getFusedLocationProviderClient(c).getCurrentLocation(Priority.PRIORITY_HIGH_ACCURACY, CancellationTokenSource().token)
                .addOnSuccessListener { l -> if (l != null) thread {
                    Net.post(c, "/delivery-man/record-location-data", mapOf("token" to tok, "latitude" to "%.6f".format(Locale.US, l.latitude),
                        "longitude" to "%.6f".format(Locale.US, l.longitude), "location" to "", "m" to "ring"))
                    Store.setLastSent(c, System.currentTimeMillis())
                } }
        } catch (e: Exception) { }
    }
}
