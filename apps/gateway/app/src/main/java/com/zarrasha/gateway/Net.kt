package com.zarrasha.gateway

import android.content.Context
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/** Talks to the ZarRide server with the gateway key. Settings are kept only on this phone. */
object Net {
    private const val PREFS = "gw"
    const val DEFAULT_URL = "https://admin.zarrasha.com/beta/api/v1/zr-mob-app"

    fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    fun base(c: Context): String = (prefs(c).getString("url", DEFAULT_URL) ?: DEFAULT_URL).trimEnd('/')
    fun key(c: Context): String = prefs(c).getString("key", "") ?: ""

    fun status(c: Context, text: String) {
        prefs(c).edit().putString("status", text).putLong("status_at", System.currentTimeMillis()).apply()
    }

    /** POST JSON to base + path; returns the "data" object, or throws with the server's message. */
    fun post(c: Context, path: String, body: JSONObject): JSONObject {
        val conn = URL(base(c) + path).openConnection() as HttpURLConnection
        try {
            conn.requestMethod = "POST"
            conn.connectTimeout = 15000
            conn.readTimeout = 20000
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            conn.setRequestProperty("Accept", "application/json")
            conn.setRequestProperty("X-Gateway-Key", key(c))
            conn.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
            val code = conn.responseCode
            val text = (if (code in 200..299) conn.inputStream else conn.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
            val j = try { JSONObject(text) } catch (e: Exception) { throw RuntimeException("Server answer $code") }
            if (!j.optBoolean("ok", false)) throw RuntimeException(j.optString("error", "Server answer $code"))
            return j.optJSONObject("data") ?: JSONObject()
        } finally {
            conn.disconnect()
        }
    }
}
