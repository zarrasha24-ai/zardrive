package com.zarrasha.gateway

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/** Starts the gateway again after the phone restarts, if it was on. */
class BootReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (i.action != Intent.ACTION_BOOT_COMPLETED) return
        if (Net.prefs(c).getBoolean("on", false) && Net.key(c).isNotEmpty()) c.startForegroundService(Intent(c, GatewayService::class.java))
    }
}
