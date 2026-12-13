package __PKG__

// Zarrasha Rider (Flutter, owner 2 Dec 2026): first-open Setup and Phone check, the same screens as the Kotlin app.

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts

/** Small helpers so the native screens look like the Zarrasha customer app (red bar, white rounded cards). */
object Ui {
    const val RED = 0xFFCE0E2D.toInt()
    const val INK = 0xFF101828.toInt()
    const val MUT = 0xFF667085.toInt()
    const val LINE = 0xFFEAECF0.toInt()
    const val BG = 0xFFF7F7F8.toInt()
    const val GREEN = 0xFF067647.toInt()
    const val GREEN_BG = 0xFFECFDF3.toInt()
    const val BAD = 0xFFB42318.toInt()
    const val BAD_BG = 0xFFFEF3F2.toInt()

    fun dp(c: Context, v: Int) = (v * c.resources.displayMetrics.density).toInt()

    fun round(color: Int, radius: Int, stroke: Int = 0, strokeColor: Int = LINE) = GradientDrawable().apply {
        setColor(color); cornerRadius = radius.toFloat(); if (stroke > 0) setStroke(stroke, strokeColor)
    }

    fun text(c: Context, s: CharSequence, size: Float, color: Int = INK, bold: Boolean = false, center: Boolean = false) = TextView(c).apply {
        text = s; textSize = size; setTextColor(color)
        if (bold) typeface = Typeface.DEFAULT_BOLD
        if (center) gravity = Gravity.CENTER
        setLineSpacing(0f, 1.15f)
    }

    fun button(c: Context, s: String, primary: Boolean = true, onClick: () -> Unit) = TextView(c).apply {
        text = s; textSize = 15f; gravity = Gravity.CENTER; typeface = Typeface.DEFAULT_BOLD
        setTextColor(if (primary) Color.WHITE else MUT)
        background = if (primary) round(RED, dp(c, 12)) else null
        setPadding(dp(c, 14), dp(c, 13), dp(c, 14), dp(c, 13))
        isClickable = true; isFocusable = true
        setOnClickListener { onClick() }
    }

    fun card(c: Context) = LinearLayout(c).apply {
        orientation = LinearLayout.VERTICAL
        background = round(Color.WHITE, dp(c, 16), dp(c, 1), LINE)
        setPadding(dp(c, 14), dp(c, 6), dp(c, 14), dp(c, 6))
    }

    fun pill(c: Context, s: String, good: Boolean) = TextView(c).apply {
        text = s; textSize = 12f; typeface = Typeface.DEFAULT_BOLD
        setTextColor(if (good) GREEN else BAD)
        background = round(if (good) GREEN_BG else BAD_BG, dp(c, 99))
        setPadding(dp(c, 10), dp(c, 3), dp(c, 10), dp(c, 3))
    }

    fun lp(w: Int = ViewGroup.LayoutParams.MATCH_PARENT, h: Int = ViewGroup.LayoutParams.WRAP_CONTENT, top: Int = 0) =
        LinearLayout.LayoutParams(w, h).apply { topMargin = top }

    /** Red top bar with the Z logo (or a back arrow) and a title – same as the customer app. */
    fun topBar(a: Activity, title: String, back: Boolean): View {
        val bar = LinearLayout(a).apply {
            orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL
            setBackgroundColor(RED); setPadding(dp(a, 12), 0, dp(a, 12), 0)
        }
        if (back) {
            bar.addView(text(a, "‹", 30f, Color.WHITE).apply { setPadding(dp(a, 4), 0, dp(a, 14), dp(a, 4)); setOnClickListener { a.finish() } })
        } else {
            bar.addView(ImageView(a).apply {
                setImageResource(R.mipmap.ic_launcher)
                background = round(Color.WHITE, dp(a, 7)); setPadding(dp(a, 2), dp(a, 2), dp(a, 2), dp(a, 2))
            }, LinearLayout.LayoutParams(dp(a, 30), dp(a, 30)).apply { rightMargin = dp(a, 10) })
        }
        bar.addView(text(a, title, 16f, Color.WHITE, true))
        bar.layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(a, 54))
        return bar
    }

    /** Page = red bar + scrolling column (returned) on the light grey background. */
    fun page(a: Activity, title: String, back: Boolean): LinearLayout {
        val root = LinearLayout(a).apply { orientation = LinearLayout.VERTICAL; setBackgroundColor(BG) }
        root.addView(topBar(a, title, back))
        val col = LinearLayout(a).apply { orientation = LinearLayout.VERTICAL; setPadding(dp(a, 16), dp(a, 16), dp(a, 16), dp(a, 24)) }
        val sv = ScrollView(a).apply { addView(col, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT)) }
        root.addView(sv, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f))
        root.fitsSystemWindows = true
        a.window.statusBarColor = RED
        androidx.core.view.ViewCompat.setOnApplyWindowInsetsListener(root) { v, ins ->
            val b = ins.getInsets(androidx.core.view.WindowInsetsCompat.Type.systemBars())
            v.setPadding(b.left, b.top, b.right, b.bottom); androidx.core.view.WindowInsetsCompat.CONSUMED
        }
        root.setBackgroundColor(RED); sv.setBackgroundColor(BG)
        a.setContentView(root)
        return col
    }
}

/** Shows the real phone status every time; every red row has a button that opens the exact setting. */
class PhoneCheckActivity : ComponentActivity() {

    override fun onResume() {
        super.onResume()
        draw()
    }

    private var askedAt = 0L
    private val fgAsk = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { draw() }
    /** Android 11+: asking for background location opens the app's Location page straight away ("Allow all the time" is one tap).
     *  If Android answers at once (rider said no twice before), it will not show the page – then open App info with a hint. */
    private val bgAsk = registerForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (!ok && System.currentTimeMillis() - askedAt < 600) openLocationByHand()
        draw()
    }

    private fun openLocationByHand() {
        Toast.makeText(this, "Tap Permissions → Location → \"Allow all the time\"", Toast.LENGTH_LONG).show()
        startActivity(appSettings())
    }

    private fun fixLocation() {
        if (!Phone.location(this)) { LocNotice.ask(this) { fgAsk.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)) }; return }
        if (Build.VERSION.SDK_INT < 29) { openLocationByHand(); return }
        LocNotice.ask(this) { askedAt = System.currentTimeMillis(); bgAsk.launch(Manifest.permission.ACCESS_BACKGROUND_LOCATION) }   // update 759: notice first
    }

    private fun appSettings() = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))

    @SuppressLint("BatteryLife")
    private fun draw() {
        val after = intent.getBooleanExtra("afterSetup", false)
        val col = Ui.page(this, "Phone check", back = !after)
        col.addView(Ui.text(this, "Phone check", 22f, Ui.INK, true))
        col.addView(Ui.text(this, "Everything must be green to get orders and be tracked when the phone is locked.", 14f, Ui.MUT), Ui.lp(top = Ui.dp(this, 4)))

        data class Row(val icon: String, val name: String, val ok: Boolean, val okText: String, val badText: String, val fix: String, val open: () -> Unit)
        val notifFix = {
            if (Build.VERSION.SDK_INT >= 26) startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
            else startActivity(appSettings())
        }
        val rows = listOf(
            Row("🔔", "Order alerts", Phone.notifications(this), "On", "Off", "Turn on alerts", notifFix),
            Row("📍", "Location permission", Phone.background(this) && Phone.location(this), "All the time",
                if (Phone.location(this)) "Only while open" else "Not allowed", "Allow all the time") { fixLocation() },
            Row("🎯", "Precise location", Phone.precise(this), "On", "Off", "Turn on precise") { startActivity(appSettings()) },
            Row("🛰️", "Phone GPS", Phone.gps(this), "On", "Off", "Turn on GPS") { startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)) },
            Row("🔋", "Keep running (battery)", Phone.battery(this), "Allowed", "Can be closed", "Allow") {
                try { startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))) }
                catch (e: Exception) { startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) }
            },
            Row("📶", "Internet", Phone.internet(this), "OK", "No internet", "Open settings") { startActivity(Intent(Settings.ACTION_WIRELESS_SETTINGS)) }
        )
        val card = Ui.card(this)
        rows.forEachIndexed { k, r ->
            val line = LinearLayout(this).apply { orientation = LinearLayout.HORIZONTAL; gravity = Gravity.CENTER_VERTICAL; setPadding(0, Ui.dp(this@PhoneCheckActivity, 11), 0, Ui.dp(this@PhoneCheckActivity, 11)) }
            line.addView(Ui.text(this, r.icon + "  " + r.name, 14.5f), LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
            line.addView(Ui.pill(this, if (r.ok) r.okText else r.badText, r.ok))
            card.addView(line)
            if (k < rows.size - 1) card.addView(android.view.View(this).apply { setBackgroundColor(Ui.LINE) }, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 1))
        }
        col.addView(card, Ui.lp(top = Ui.dp(this, 14)))

        val bad = rows.filter { !it.ok }
        if (bad.isEmpty()) {
            col.addView(Ui.text(this, "✅  All good – you will get orders and be tracked while online, also with the phone locked.", 14f, Ui.GREEN).apply {
                background = Ui.round(Ui.GREEN_BG, Ui.dp(this@PhoneCheckActivity, 14)); setPadding(Ui.dp(this@PhoneCheckActivity, 14), Ui.dp(this@PhoneCheckActivity, 12), Ui.dp(this@PhoneCheckActivity, 14), Ui.dp(this@PhoneCheckActivity, 12))
            }, Ui.lp(top = Ui.dp(this, 14)))
        } else {
            bad.forEach { r ->
                col.addView(Ui.text(this, "${r.name}: ${r.badText}", 13.5f, Ui.BAD, true).apply {
                    background = Ui.round(Ui.BAD_BG, Ui.dp(this@PhoneCheckActivity, 12)); setPadding(Ui.dp(this@PhoneCheckActivity, 12), Ui.dp(this@PhoneCheckActivity, 10), Ui.dp(this@PhoneCheckActivity, 12), Ui.dp(this@PhoneCheckActivity, 10))
                }, Ui.lp(top = Ui.dp(this, 12)))
                if (r.name == "Location permission" && Phone.location(this))
                    col.addView(Ui.text(this, "On the next screen choose \"Allow all the time\".", 13f, Ui.MUT), Ui.lp(top = Ui.dp(this, 6)))
                col.addView(Ui.button(this, r.fix) { r.open() }, Ui.lp(top = Ui.dp(this, 6)))
            }
        }
        col.addView(Ui.button(this, if (after) "Open ZarRide Driver App" else "Done", primary = bad.isEmpty()) {
            if (after) startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP))
            finish()
        }, Ui.lp(top = Ui.dp(this, 18)))
        // tell the running service about any change (e.g. location just allowed)
        LocationService.sync(this)
    }
}

/**
 * First open after install: asks every permission one at a time (Android's own popups),
 * then shows the Phone check. Can be opened again from the rider app (Profile → Phone check).
 */
class SetupActivity : ComponentActivity() {

    private data class Step(val icon: String, val title: String, val text: String, val button: String, val done: () -> Boolean, val ask: () -> Unit)

    private var i = -1
    private lateinit var steps: List<Step>

    private val notifAsk = registerForActivityResult(ActivityResultContracts.RequestPermission()) { refresh() }
    private val locAsk = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { refresh() }
    private val settingsBack = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { refresh() }
    private var bgAt = 0L
    private val bgAsk = registerForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (!ok && System.currentTimeMillis() - bgAt < 600) {
            android.widget.Toast.makeText(this, "Tap Permissions → Location → \"Allow all the time\"", android.widget.Toast.LENGTH_LONG).show()
            settingsBack.launch(appSettings())
        } else refresh()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        steps = listOf(
            Step("🔔", "Order alerts", "A loud alert for every new order – even when the phone is locked.", "Allow notifications",
                { Phone.notifications(this) }) {
                if (Build.VERSION.SDK_INT >= 33) notifAsk.launch(Manifest.permission.POST_NOTIFICATIONS)
                else settingsBack.launch(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
            },
            Step("📍", "Your Location", LocNotice.text(this) + "\n\nKeep \"Precise\" selected.", "Allow Location",
                { Phone.precise(this) }) {
                locAsk.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
            },
            Step("🔒", LocNotice.TITLE, LocNotice.text(this), "Continue",
                { Phone.background(this) }) {
                if (!Phone.location(this)) { locAsk.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION)); return@Step }
                // Android 10+: this request opens the app's Location page directly ("Allow all the time"); if Android refuses at once, open App info
                bgAt = System.currentTimeMillis()
                if (Build.VERSION.SDK_INT >= 29) bgAsk.launch(Manifest.permission.ACCESS_BACKGROUND_LOCATION) else settingsBack.launch(appSettings())
            },
            Step("🔋", "Keep running", "Stop Android from closing " + applicationInfo.loadLabel(packageManager) + " to save battery, so orders and tracking never stop.", "Allow",
                { Phone.battery(this) }) { askBattery() }
        )
        next()
    }

    override fun onResume() {
        super.onResume()
        refresh()
    }

    /** After a popup or settings page: move on if this step is now done, otherwise stay (rider can tap Not now). */
    private fun refresh() {
        if (i in steps.indices && steps[i].done()) next()
    }

    private fun appSettings() = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))

    @SuppressLint("BatteryLife")
    private fun askBattery() {
        try { settingsBack.launch(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))) }
        catch (e: Exception) { settingsBack.launch(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) }
    }

    /** Go to the next step that is not done yet; after the last one show the Phone check. */
    private fun next() {
        do { i++ } while (i < steps.size && steps[i].done())
        if (i >= steps.size) {
            Store.setSetupDone(this)
            startActivity(Intent(this, PhoneCheckActivity::class.java).putExtra("afterSetup", true))
            finish(); return
        }
        show(steps[i])
    }

    private fun show(s: Step) {
        val col = Ui.page(this, "Setup · ${i + 1} of ${steps.size}", back = false)
        col.gravity = Gravity.CENTER_HORIZONTAL
        if (i == 0) {
            col.addView(ImageView(this).apply { setImageResource(R.mipmap.ic_launcher) },
                LinearLayout.LayoutParams(Ui.dp(this, 76), Ui.dp(this, 76)).apply { topMargin = Ui.dp(this@SetupActivity, 8) })
            col.addView(Ui.text(this, "Welcome to " + applicationInfo.loadLabel(packageManager), 20f, Ui.INK, true, true), Ui.lp(top = Ui.dp(this, 12)))
            col.addView(Ui.text(this, "A few quick permissions so you get orders and dispatch can see you. Takes 1 minute.", 14f, Ui.MUT, center = true), Ui.lp(top = Ui.dp(this, 6)))
        }
        val circle = Ui.text(this, s.icon, 34f, center = true).apply { background = Ui.round(0xFFFEECEF.toInt(), Ui.dp(this@SetupActivity, 99)) }
        col.addView(circle, LinearLayout.LayoutParams(Ui.dp(this, 84), Ui.dp(this, 84)).apply { topMargin = Ui.dp(this@SetupActivity, if (i == 0) 22 else 26) })
        col.addView(Ui.text(this, s.title, 20f, Ui.INK, true, true), Ui.lp(top = Ui.dp(this, 14)))
        col.addView(Ui.text(this, s.text, 14.5f, Ui.MUT, center = true), Ui.lp(top = Ui.dp(this, 8)))
        if (s.title == LocNotice.TITLE) LocNotice.add(this, col)   // update 759
        else if (s.title == "Your Location") LocNotice.add(this, col, how = false)   // Play: notice before the first location question too
        col.addView(Ui.button(this, s.button) { s.ask() }, Ui.lp(top = Ui.dp(this, if (s.title == LocNotice.TITLE || s.title == "Your Location") 16 else 26)))
        col.addView(Ui.button(this, "Not now", primary = false) { next() }, Ui.lp(top = Ui.dp(this, 4)))
        val dots = LinearLayout(this).apply { gravity = Gravity.CENTER }
        steps.indices.forEach { k ->
            dots.addView(android.view.View(this).apply { background = Ui.round(if (k == i) Ui.RED else 0xFFD0D5DD.toInt(), Ui.dp(this@SetupActivity, 4)) },
                LinearLayout.LayoutParams(Ui.dp(this, if (k == i) 18 else 8), Ui.dp(this, 8)).apply { leftMargin = Ui.dp(this@SetupActivity, 3); rightMargin = Ui.dp(this@SetupActivity, 3) })
        }
        col.addView(dots, Ui.lp(top = Ui.dp(this, 14)))
        col.setBackgroundColor(Color.TRANSPARENT)
    }
}


/**
 * Update 759 (owner: "create a clear screen for allow location"): the notice shown before Android asks for "Allow all the time".
 * Google Play asks for a clear notice in the app, before the permission request, that says what location is collected, why,
 * and that it is used also when the app is closed or not in use.
 */
object LocNotice {
    const val TITLE = "Allow Location During Duty Time"   // owner wording, 8 Dec 2026
    const val TEXT = "ZarRide Driver App collects your location to send you orders and rides near you, show customers and Zarrasha Support where you are on a trip, and share your live place if you press SOS. This happens even when the app is closed or not in use, but only during your duty time, while you are Online. Your location is never sold, never shared or used for adverts, and never collected after you go Offline."
    /** The notice names the app as it is installed (ZarRide Driver App, or ZarRide Driver on Google Play). */
    fun text(c: android.content.Context): String = TEXT.replace("ZarRide Driver App", c.applicationInfo.loadLabel(c.packageManager).toString())
    fun add(a: android.app.Activity, col: LinearLayout, how: Boolean = true) {
        val d = { v: Int -> Ui.dp(a, v) }
        val card = LinearLayout(a).apply { orientation = LinearLayout.VERTICAL; background = Ui.round(Color.WHITE, d(14), d(1)); setPadding(d(14), d(12), d(14), d(12)) }
        listOf("✅  Orders And Rides Near You" to Ui.INK, "✅  Customers And Support See You Coming" to Ui.INK, "✅  SOS Sends Your Live Place In An Emergency" to Ui.INK,
            "⛔  Never Collected After You Go Offline" to Ui.BAD, "⛔  Never Sold, Shared Or Used For Adverts" to Ui.BAD).forEach { (t, c) ->
            card.addView(Ui.text(a, t, 14f, c, c == Ui.BAD), Ui.lp(top = d(4)))
        }
        col.addView(card, Ui.lp(top = d(16)))
        if (!how) return
        // how the Android page looks: the option to choose is highlighted
        val how = LinearLayout(a).apply { orientation = LinearLayout.VERTICAL; background = Ui.round(0xFFF2F4F7.toInt(), d(14)); setPadding(d(14), d(12), d(14), d(12)) }
        how.addView(Ui.text(a, "Android Calls It \"Allow All the Time\". On the Next Screen, Choose:", 13.5f, Ui.MUT, true))
        listOf("Allow all the time" to true, "Allow only while using the app" to false, "Ask every time" to false, "Don't allow" to false).forEach { (t, on) ->
            how.addView(Ui.text(a, (if (on) "◉  " else "○  ") + t, 15f, if (on) Ui.GREEN else 0xFF98A2B3.toInt(), on).apply {
                if (on) { background = Ui.round(0xFFDCFAE6.toInt(), d(10)); setPadding(d(10), d(8), d(10), d(8)) } else setPadding(d(10), d(6), d(10), d(6))
            }, Ui.lp(top = d(6)))
        }
        col.addView(how, Ui.lp(top = d(12)))
    }
    /** For places that ask straight away (Phone check): the same notice in a box first, then Continue asks. */
    fun ask(a: android.app.Activity, go: () -> Unit) {
        android.app.AlertDialog.Builder(a).setTitle(TITLE)
            .setMessage(text(a) + "\n\n✅ Orders And Rides Near You\n✅ Customers And Support See You Coming\n✅ SOS Sends Your Live Place In An Emergency\n⛔ Never Collected After You Go Offline\n⛔ Never Sold, Shared Or Used For Adverts\n\nOn the next screen choose \"Allow all the time\". You can change it any time in Settings.")
            .setCancelable(false).setPositiveButton("Continue") { _, _ -> go() }.setNegativeButton("Not Now", null).show()
    }
}
