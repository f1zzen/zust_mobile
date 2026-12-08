package com.f1zzen.zust

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.os.Build
import android.provider.Settings

/**
 * Готовые DNS (Comss.one, dns.malw.link) через системный "Частный DNS" (Android 9+):
 * открывают ChatGPT, Claude и др. Включить сам Z.UST может только с правом
 * WRITE_SECURE_SETTINGS (выдаётся через adb), иначе открываем настройки и копируем адрес.
 */
object PrivateDns {
    /** id → адрес DNS-over-TLS; те же провайдеры, что на ПК */
    val HOSTS = mapOf("comss" to "dns.comss.one", "malw" to "dns.malw.link")

    fun supported() = Build.VERSION.SDK_INT >= 28

    fun canWrite(ctx: Context) =
        ctx.checkSelfPermission(Manifest.permission.WRITE_SECURE_SETTINGS) == PackageManager.PERMISSION_GRANTED

    /** id нашего DNS, который сейчас стоит в системе, или "". */
    fun current(ctx: Context): String {
        if (!supported()) return ""
        val host = systemHost(ctx)
        return HOSTS.entries.firstOrNull { it.value == host }?.key ?: ""
    }

    private fun systemHost(ctx: Context): String? {
        val spec = try {
            if (Settings.Global.getString(ctx.contentResolver, "private_dns_mode") == "hostname")
                Settings.Global.getString(ctx.contentResolver, "private_dns_specifier")
            else ""
        } catch (_: Exception) {
            null
        }
        if (spec != null) return spec
        val cm = ctx.getSystemService(ConnectivityManager::class.java)
        return cm.getLinkProperties(cm.activeNetwork)?.privateDnsServerName
    }

    /** id - включить этот DNS, "" - вернуть прежний. "on" / "off" - переключили сами, "manual" - открыты настройки. */
    fun set(ctx: Context, id: String): String {
        val host = HOSTS[id]
        if (canWrite(ctx)) {
            val r = ctx.contentResolver
            val p = ctx.getSharedPreferences("zust", Context.MODE_PRIVATE)
            if (host != null) {
                // прежний DNS вернём при выключении
                if (current(ctx).isEmpty()) {
                    p.edit()
                        .putString("dns_mode", Settings.Global.getString(r, "private_dns_mode") ?: "opportunistic")
                        .putString("dns_spec", Settings.Global.getString(r, "private_dns_specifier") ?: "")
                        .apply()
                }
                Settings.Global.putString(r, "private_dns_specifier", host)
                Settings.Global.putString(r, "private_dns_mode", "hostname")
                return "on"
            }
            Settings.Global.putString(r, "private_dns_specifier", p.getString("dns_spec", "") ?: "")
            Settings.Global.putString(r, "private_dns_mode", p.getString("dns_mode", "opportunistic") ?: "opportunistic")
            return "off"
        }
        if (host != null) {
            ctx.getSystemService(ClipboardManager::class.java)
                .setPrimaryClip(ClipData.newPlainText("DNS", host))
        }
        for (action in listOf(Settings.ACTION_WIRELESS_SETTINGS, Settings.ACTION_SETTINGS)) {
            try {
                ctx.startActivity(Intent(action).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                break
            } catch (_: Exception) {
            }
        }
        return "manual"
    }
}
