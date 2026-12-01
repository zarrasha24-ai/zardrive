package com.zarrasha.gateway

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.BatteryManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import android.provider.Telephony
import android.telecom.TelecomManager
import android.telephony.SmsManager
import android.telephony.TelephonyManager
import org.json.JSONArray
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

/**
 * Runs while the gateway is on: catches missed calls and customer texts and passes them to the ZarRide server,
 * and every 10 seconds sends the texts the server has queued (with this SIM's normal SMS rates).
 */
class GatewayService : Service() {
    private val pool = Executors.newSingleThreadExecutor()
    private var running = false
    private var lock: PowerManager.WakeLock? = null
    private val sent = JSONArray()
    private val failed = JSONArray()
    private var lastNumber = ""
    private var lastAt = 0L

    private val calls = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            if (i.getStringExtra(TelephonyManager.EXTRA_STATE) != TelephonyManager.EXTRA_STATE_RINGING) return
            @Suppress("DEPRECATION") val from = i.getStringExtra(TelephonyManager.EXTRA_INCOMING_NUMBER) ?: return
            val now = System.currentTimeMillis()
            if (from == lastNumber && now - lastAt < 30000) return
            lastNumber = from; lastAt = now
            endCall()
            pool.execute {
                try { Net.post(this@GatewayService, "/gw/missed", JSONObject().put("from", from)); Net.status(this@GatewayService, "Missed call passed on at " + time()) }
                catch (e: Exception) { Net.status(this@GatewayService, "Missed call not passed on: " + e.message) }
            }
        }
    }

    private val texts = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            val parts = Telephony.Sms.Intents.getMessagesFromIntent(i) ?: return
            val byFrom = LinkedHashMap<String, StringBuilder>()
            for (m in parts) { val a = m.originatingAddress ?: continue; byFrom.getOrPut(a) { StringBuilder() }.append(m.messageBody ?: "") }
            for ((from, body) in byFrom) pool.execute {
                try { Net.post(this@GatewayService, "/gw/sms", JSONObject().put("from", from).put("text", body.toString())); Net.status(this@GatewayService, "Text passed on at " + time()) }
                catch (e: Exception) { Net.status(this@GatewayService, "Text not passed on: " + e.message) }
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startAsForeground()
        if (!running) {
            running = true
            if (Build.VERSION.SDK_INT >= 33) {
                registerReceiver(calls, IntentFilter(TelephonyManager.ACTION_PHONE_STATE_CHANGED), Context.RECEIVER_EXPORTED)
                registerReceiver(texts, IntentFilter(Telephony.Sms.Intents.SMS_RECEIVED_ACTION), Context.RECEIVER_EXPORTED)
            } else {
                registerReceiver(calls, IntentFilter(TelephonyManager.ACTION_PHONE_STATE_CHANGED))
                registerReceiver(texts, IntentFilter(Telephony.Sms.Intents.SMS_RECEIVED_ACTION))
            }
            lock = (getSystemService(Context.POWER_SERVICE) as PowerManager).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "zarride:gateway").also { it.acquire() }
            pool.execute { loop() }
        }
        return START_STICKY
    }

    override fun onDestroy() {
        running = false
        try { unregisterReceiver(calls) } catch (e: Exception) {}
        try { unregisterReceiver(texts) } catch (e: Exception) {}
        try { lock?.release() } catch (e: Exception) {}
        Net.status(this, "Stopped at " + time())
        super.onDestroy()
    }

    private fun loop() {
        while (running) {
            var wait = 10
            try {
                val body = JSONObject().put("battery", battery()).put("sent", JSONArray(sent.toString())).put("failed", JSONArray(failed.toString()))
                val d = Net.post(this, "/gw/outbox", body)
                clear(sent); clear(failed)
                wait = d.optInt("every", 10).coerceIn(5, 60)
                val list = d.optJSONArray("send") ?: JSONArray()
                for (k in 0 until list.length()) {
                    val m = list.getJSONObject(k)
                    try { sms(m.getString("to"), m.getString("text")); sent.put(m.getInt("id")) }
                    catch (e: Exception) { failed.put(m.getInt("id")) }
                }
                Net.status(this, "Online · last check-in " + time() + (if (list.length() > 0) " · sent " + list.length() + " text(s)" else ""))
            } catch (e: Exception) {
                Net.status(this, "Cannot reach the server: " + e.message + " (" + time() + ")")
            }
            try { Thread.sleep(wait * 1000L) } catch (e: InterruptedException) { return }
        }
    }

    private fun clear(a: JSONArray) { while (a.length() > 0) a.remove(0) }

    @Suppress("DEPRECATION")
    private fun sms(to: String, text: String) {
        val m: SmsManager = if (Build.VERSION.SDK_INT >= 31) getSystemService(SmsManager::class.java) else SmsManager.getDefault()
        val parts = m.divideMessage(text)
        if (parts.size > 1) m.sendMultipartTextMessage(to, null, parts, null, null) else m.sendTextMessage(to, null, text, null, null)
    }

    @Suppress("DEPRECATION", "MissingPermission")
    private fun endCall() {
        if (Build.VERSION.SDK_INT < 28) return
        try { (getSystemService(Context.TELECOM_SERVICE) as TelecomManager).endCall() } catch (e: Exception) { /* the call rings out by itself */ }
    }

    private fun battery(): Int = try { (getSystemService(Context.BATTERY_SERVICE) as BatteryManager).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY) } catch (e: Exception) { -1 }

    private fun time(): String = SimpleDateFormat("h:mm:ss a", Locale.US).format(Date())

    private fun startAsForeground() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(NotificationChannel("gw", "ZarRide Gateway", NotificationManager.IMPORTANCE_LOW))
        val n: Notification = Notification.Builder(this, "gw").setContentTitle("ZarRide Gateway is on")
            .setContentText("Missed calls and texts go to ZarRide").setSmallIcon(android.R.drawable.sym_action_call).setOngoing(true).build()
        if (Build.VERSION.SDK_INT >= 29) startForeground(1, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC) else startForeground(1, n)
    }
}
