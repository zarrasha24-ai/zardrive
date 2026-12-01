package com.zarrasha.gateway

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.text.InputType
import android.view.ViewGroup
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView

/** One screen: server address, gateway key, Start and Stop, and what the gateway did last. */
class MainActivity : Activity() {
    private lateinit var status: TextView
    private val ui = Handler(Looper.getMainLooper())
    private val tick = object : Runnable { override fun run() { show(); ui.postDelayed(this, 2000) } }

    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        val p = Net.prefs(this)
        val pad = (16 * resources.displayMetrics.density).toInt()
        val col = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(pad, pad, pad, pad) }
        fun label(t: String, size: Float = 15f, bold: Boolean = false) = TextView(this).apply { text = t; textSize = size; setTextColor(Color.parseColor("#15181C")); if (bold) setTypeface(typeface, Typeface.BOLD); setPadding(0, pad / 2, 0, pad / 4) }
        col.addView(label("ZarRide Gateway", 24f, true))
        col.addView(label("Keep this phone on the charger with the Zarrasha SIM, Wi-Fi or data on. Missed calls and customer texts go to ZarRide; ZarRide's texts go out from this SIM."))
        col.addView(label("Server address", 14f, true))
        val url = EditText(this).apply { setText(p.getString("url", Net.DEFAULT_URL)); inputType = InputType.TYPE_TEXT_VARIATION_URI; textSize = 14f }
        col.addView(url)
        col.addView(label("Gateway key (from ZarRide › Missed-Call Ride)", 14f, true))
        val key = EditText(this).apply { setText(p.getString("key", "")); inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD; textSize = 14f }
        col.addView(key)
        val start = Button(this).apply { text = "Save and Start"; setBackgroundColor(Color.parseColor("#C91312")); setTextColor(Color.WHITE) }
        val stop = Button(this).apply { text = "Stop" }
        col.addView(start); col.addView(stop)
        status = label("", 15f)
        col.addView(status)
        start.setOnClickListener {
            p.edit().putString("url", url.text.toString().trim()).putString("key", key.text.toString().trim()).putBoolean("on", true).apply()
            ask()
            startForegroundService(Intent(this, GatewayService::class.java))
            Net.status(this, "Starting…")
        }
        stop.setOnClickListener {
            p.edit().putBoolean("on", false).apply()
            stopService(Intent(this, GatewayService::class.java))
        }
        setContentView(ScrollView(this).apply { addView(col, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT); setBackgroundColor(Color.WHITE) })
        ask()
    }

    override fun onResume() { super.onResume(); ui.post(tick) }
    override fun onPause() { super.onPause(); ui.removeCallbacks(tick) }

    private fun show() {
        val p = Net.prefs(this)
        status.text = (if (p.getBoolean("on", false)) "Gateway is ON\n" else "Gateway is OFF\n") + (p.getString("status", "") ?: "")
    }

    private fun ask() {
        val want = mutableListOf(Manifest.permission.READ_PHONE_STATE, Manifest.permission.READ_CALL_LOG, Manifest.permission.RECEIVE_SMS, Manifest.permission.SEND_SMS)
        if (Build.VERSION.SDK_INT >= 28) want.add(Manifest.permission.ANSWER_PHONE_CALLS)
        if (Build.VERSION.SDK_INT >= 33) want.add(Manifest.permission.POST_NOTIFICATIONS)
        val missing = want.filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (missing.isNotEmpty()) requestPermissions(missing.toTypedArray(), 1)
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        if (!pm.isIgnoringBatteryOptimizations(packageName)) {
            try { startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))) } catch (e: Exception) {}
        }
    }
}
