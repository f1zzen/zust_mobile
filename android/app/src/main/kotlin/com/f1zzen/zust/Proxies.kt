package com.f1zzen.zust

import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** Прокси для Telegram (MTProto) с mtproxy.bar - тот же список, что на ПК. */
object Proxies {
    private const val URL_PUBLIC = "https://proxy-public.llimonix.dev/v1/public-proxies"
    // ключ дал автор сервиса для Z.UST
    private const val KEY = "ZWdBvAuh78EF+ZalPojLYf0070isoiKQryiBtJVvME4="

    /** host, port, secret, country */
    fun fetch(): List<Map<String, String>> {
        val c = URL(URL_PUBLIC).openConnection() as HttpURLConnection
        c.connectTimeout = 10_000
        c.readTimeout = 15_000
        val body = try {
            if (c.responseCode !in 200..299) throw Exception("сервер прокси ответил ${c.responseCode}")
            c.inputStream.bufferedReader().readText()
        } finally {
            c.disconnect()
        }
        val enc = JSONObject(body)
        val b64 = { s: String -> Base64.decode(s, Base64.DEFAULT) }
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(b64(KEY), "AES"), GCMParameterSpec(128, b64(enc.getString("iv"))))
        val list = JSONArray(String(cipher.doFinal(b64(enc.getString("ct"))), Charsets.UTF_8))

        return (0 until list.length()).mapNotNull { i ->
            val p = list.optJSONObject(i) ?: return@mapNotNull null
            val host = p.optString("host")
            val port = p.opt("port")?.toString().orEmpty()
            val secret = p.optString("secret")
            // пустой порт - прокси через веб, такие не показываем
            if (host.isEmpty() || port.isEmpty() || secret.isEmpty()) return@mapNotNull null
            val country = p.optString("country").uppercase().takeIf { it.length == 2 && it.all(Char::isLetter) } ?: "??"
            mapOf("host" to host, "port" to port, "secret" to secret, "country" to country)
        }
    }
}
