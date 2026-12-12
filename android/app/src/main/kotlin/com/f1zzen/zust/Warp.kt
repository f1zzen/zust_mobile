package com.f1zzen.zust

import android.content.Context
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.math.BigInteger
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyPairGenerator
import java.security.SecureRandom
import java.security.interfaces.ECPrivateKey
import java.security.interfaces.ECPublicKey
import java.security.spec.ECGenParameterSpec
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Cloudflare WARP через mihomo: AmneziaWG с маскировкой и MASQUE, прокси 127.0.0.1:9050.
 * Регистрация идёт через воркер Z.UST: api.cloudflareclient.com из России не открывается.
 * Конфиг собирается так же, как в core/src/bypass/warp.rs Z.UST для ПК.
 */
object Warp {
    /** Сначала напрямую (у каждого пользователя свой лимит Cloudflare), не вышло - через воркер Z.UST. */
    private const val REG_DIRECT = "https://api.cloudflareclient.com/v0a4471/reg"
    private const val REG_WORKER = "https://api.f1zzen.lol/warp/reg"
    const val CONTROL_PORT = 9051
    const val GROUP = "WARP"
    const val CHECK_URL = "https://cp.cloudflare.com/generate_204"

    /** Куда стучится AWG (null - адрес из регистрации): провайдеры режут разные порты. */
    private val AWG_ENDPOINTS = listOf(null to 2408, "188.114.97.3" to 8886, null to 4500, "188.114.97.3" to 1701)

    /**
     * Устройство AWG и MASQUE. more_wg / more_mq - отдельные устройства для остальных выходов, если их
     * зарегистрировали ранние сборки 1.1.0; новых не регистрируем: у Cloudflare лимит.
     * Нет mq_key - MASQUE ещё не зарегистрирован.
     */
    class Account(val json: JSONObject) {
        private fun top(prefix: String) = JSONObject()
            .put("key", json.getString("${prefix}_key")).put("v4", json.getString("${prefix}_v4"))
            .put("v6", json.getString("${prefix}_v6")).put("peer", json.getString("${prefix}_peer"))
            .put("host", json.getString("${prefix}_host"))

        fun more(kind: String): JSONArray = json.optJSONArray("more_$kind") ?: JSONArray().also { json.put("more_$kind", it) }
        fun hasMq() = json.optString("mq_key").isNotEmpty()
        fun wg(i: Int): JSONObject = if (i == 0) top("wg") else more("wg").optJSONObject(i - 1) ?: top("wg")
        fun mq(i: Int): JSONObject? = when {
            !hasMq() -> null
            i == 0 -> top("mq")
            else -> more("mq").optJSONObject(i - 1) ?: top("mq")
        }
        fun setMq(d: JSONObject) {
            for (k in listOf("key", "v4", "v6", "peer", "host")) json.put("mq_$k", d.getString(k))
        }
    }

    fun load(dir: File): Account? = try {
        Account(JSONObject(File(dir, "account.json").readText()))
    } catch (_: Exception) {
        null
    }

    /** Сохранённое устройство или новое. Без AWG не подключиться; MASQUE не вышел - попробуем в следующий раз. */
    fun account(dir: File, log: (String) -> Unit): Account {
        val a = load(dir) ?: run {
            log("Регистрирую устройство в Cloudflare WARP…")
            val wg = registerWg()
            val json = JSONObject()
            for (k in listOf("key", "v4", "v6", "peer", "host")) json.put("wg_$k", wg.getString(k))
            Account(json)
        }
        if (!a.hasMq()) {
            try {
                a.setMq(registerMq())
            } catch (e: Exception) {
                log("MASQUE не зарегистрирован: ${e.message}")
            }
        }
        File(dir, "account.json").writeText(a.json.toString())
        return a
    }

    private fun regBody(pub: ByteArray): JSONObject {
        val tos = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
            .apply { timeZone = TimeZone.getTimeZone("UTC") }.format(Date())
        return JSONObject()
            .put("key", b64(pub)).put("tos", tos).put("model", "PC").put("type", "Android")
            .put("locale", "en_US").put("key_type", "curve25519").put("tunnel_type", "wireguard")
    }

    private fun device(r: JSONObject, key: String): JSONObject {
        val cfg = r.getJSONObject("config")
        val addr = cfg.getJSONObject("interface").getJSONObject("addresses")
        val peer = cfg.getJSONArray("peers").getJSONObject(0)
        return JSONObject().put("key", key).put("v4", addr.getString("v4")).put("v6", addr.getString("v6"))
            // у MASQUE ключ сервера в PEM → base64 DER: без строк BEGIN/END
            .put("peer", peer.getString("public_key").lines().filter { !it.startsWith("-----") }.joinToString(""))
            .put("host", peer.getJSONObject("endpoint").getString("v4").substringBeforeLast(':'))
    }

    private fun registerWg(): JSONObject {
        val wg = X25519.privateKey()
        return device(send("", regBody(X25519.publicKey(wg))), b64(wg))
    }

    /** MASQUE: регистрируем устройство и меняем его ключ на P-256. */
    private fun registerMq(): JSONObject {
        val b = send("", regBody(X25519.publicKey(X25519.privateKey())))
        val kp = KeyPairGenerator.getInstance("EC").apply { initialize(ECGenParameterSpec("secp256r1")) }.generateKeyPair()
        val m = send(
            "/${b.getString("id")}",
            JSONObject().put("key", b64(kp.public.encoded)).put("key_type", "secp256r1").put("tunnel_type", "masque"),
            b.getString("token"),
        )
        return device(m, b64(sec1(kp.private as ECPrivateKey, kp.public as ECPublicKey)))
    }

    private const val MASKS_GIST = "https://gist.githubusercontent.com/f1zzen/92a5742eb95e6e1922b268e9dd586f45/raw/warp_masks.txt"
    private const val MASKS_WORKER = "https://api.f1zzen.lol/gist/warp_masks.txt"
    private val NAME = Regex("[a-z0-9_-]{1,20}")
    private val TAGS = Regex("""(?:<(?:b 0x(?:[0-9a-fA-F]{2})+|r[cd]? (?:\d{1,3}|1000)|t|c)>)+""")

    /** Маски из gist или кэша; null - встроенные. */
    @Volatile private var remoteMasks: String? = null

    /** Только теги AmneziaWG: текст из gist попадает прямо в конфиг mihomo. */
    fun validMask(s: String) = s.length <= 8000 && TAGS.matches(s)

    /** Строки `имя|i1|i2` → (i1, i2); неверные пропускаются. */
    fun parseMasks(text: String): List<Pair<String, String>> = text.lines()
        .filter { !it.startsWith("#") }
        .mapNotNull { line ->
            val p = line.trimEnd('\r').split('|')
            val i2 = p.getOrNull(2) ?: ""
            val ok = p.size in 2..3 && NAME.matches(p[0]) && validMask(p[1]) && (i2.isEmpty() || validMask(i2))
            if (ok) p[1] to i2 else null
        }

    private fun builtin(ctx: Context) = ctx.assets.open("warp_masks.txt").bufferedReader().readText()

    /** Маски: gist → кэш → встроенные. true - не встроенные. */
    fun loadMasks(ctx: Context, dir: File): Boolean {
        val cache = File(dir, "masks.txt")
        val ok = { t: String -> parseMasks(t).isNotEmpty() }
        val text = (fetchMasks(MASKS_GIST)?.takeIf(ok) ?: fetchMasks(MASKS_WORKER)?.takeIf(ok))
            ?.also { runCatching { cache.writeText(it) } }
            ?: runCatching { cache.readText() }.getOrNull()?.takeIf(ok)
        remoteMasks = text?.takeIf { parseMasks(it) != parseMasks(builtin(ctx)) }
        return remoteMasks != null
    }

    fun useBuiltinMasks() {
        remoteMasks = null
    }

    private fun fetchMasks(url: String): String? = try {
        val c = URL(url).openConnection(java.net.Proxy.NO_PROXY) as HttpURLConnection
        c.connectTimeout = 2_000
        c.readTimeout = 2_000
        // воркер пропускает только эту строку User-Agent
        c.setRequestProperty("User-Agent", "Zust/1.0")
        try {
            if (c.responseCode == 200) c.inputStream.bufferedReader().readText() else null
        } finally {
            c.disconnect()
        }
    } catch (_: Exception) {
        null
    }

    private fun masks(ctx: Context): List<Pair<String, String>> =
        parseMasks(remoteMasks ?: builtin(ctx)).map { (i1, i2) -> i1 to if (i2.isEmpty()) "" else "\n    i2: $i2" }

    /** Выходы в порядке, в котором их пробует fallback: (имя, yaml без имени). */
    fun outbounds(ctx: Context, a: Account): List<Pair<String, String>> {
        val masks = masks(ctx)
        val out = ArrayList<Pair<String, String>>()
        for ((server, port) in AWG_ENDPOINTS) {
            for ((i1, i2) in masks) {
                // устройства не хватило (регистрация не прошла) - выход пропускаем
                val d = a.wg(out.size)
                out += "AWG ${out.size + 1}" to """
                    |  type: wireguard
                    |  server: ${server ?: d.getString("host")}
                    |  port: $port
                    |  ip: ${d.getString("v4")}
                    |  ipv6: ${d.getString("v6")}
                    |  private-key: ${d.getString("key")}
                    |  public-key: ${d.getString("peer")}
                    |  allowed-ips: ['0.0.0.0/0', '::/0']
                    |  udp: true
                    |  mtu: 1280
                    |  remote-dns-resolve: true
                    |  dns: [1.1.1.1, 1.0.0.1]
                    |  amnezia-wg-option:
                    |    version: 3
                    |    jc: 6
                    |    jmin: 10
                    |    jmax: 50
                    |    i1: $i1$i2
                    |""".trimMargin()
            }
        }
        for ((i, pair) in listOf("MASQUE" to "", "MASQUE h2" to "  network: h2\n").withIndex()) {
            val d = a.mq(i) ?: continue
            out += pair.first to """
                |  type: masque
                |  server: ${d.getString("host")}
                |  port: 443
                |  sni: 4pda.to
                |  ip: ${d.getString("v4")}
                |  ipv6: ${d.getString("v6")}
                |  private-key: ${d.getString("key")}
                |  public-key: ${d.getString("peer")}
                |  mtu: 1280
                |  udp: true
                |  remote-dns-resolve: true
                |  dns: [1.1.1.1, 1.0.0.1]
                |""".trimMargin() + pair.second
        }
        return out
    }

    fun config(ctx: Context, a: Account): String = buildString {
        val list = outbounds(ctx, a)
        append("mixed-port: 9050\nbind-address: 127.0.0.1\nallow-lan: false\nipv6: true\n")
        append("mode: rule\nlog-level: warning\nexternal-controller: 127.0.0.1:$CONTROL_PORT\n")
        append("profile:\n  store-selected: false\n\nproxies:\n")
        list.forEach { (name, body) -> append("- name: \"$name\"\n$body") }
        append("\nproxy-groups:\n- name: $GROUP\n  type: fallback\n  url: $CHECK_URL\n")
        append("  interval: 60\n  timeout: 3000\n  lazy: false\n  max-failed-times: 2\n  proxies:\n")
        list.forEach { append("    - \"${it.first}\"\n") }
        append("\nrules:\n- MATCH,$GROUP\n")
    }

    /** Через какой выход сейчас идёт трафик. Сразу после запуска mihomo может ещё не знать. */
    fun current(): String? {
        repeat(20) {
            now()?.let { return it }
            Thread.sleep(500)
        }
        return null
    }

    private fun now(): String? = control("GET", "/proxies/$GROUP")?.let {
        JSONObject(it).optString("now").ifEmpty { null }?.takeIf { n -> n != GROUP }
    }

    /** Пересоздать соединения: после смены сети mihomo шлёт пакеты со старого адреса. */
    /** Проверить все выходы группы: fallback сразу переходит на первый живой. true - хоть один ответил. */
    fun testGroup(): Boolean = control("GET", "/group/$GROUP/delay?url=$CHECK_URL&timeout=4000")?.let {
        try {
            val o = JSONObject(it)
            o.keys().asSequence().any { k -> o.opt(k) is Number }
        } catch (_: Exception) {
            false
        }
    } ?: false

    fun reload(): Boolean = control("PUT", "/configs?force=true", """{"path":""}""") != null

    /**
     * Запрос к управлению mihomo. Обычный сокет, а не HttpURLConnection: тот на Android 9+
     * молча отказывается от http:// без отдельного разрешения.
     */
    private fun control(method: String, path: String, body: String = ""): String? = try {
        java.net.Socket().use { sock ->
            sock.connect(java.net.InetSocketAddress("127.0.0.1", CONTROL_PORT), 2000)
            sock.soTimeout = 10_000
            val data = body.toByteArray()
            sock.getOutputStream().apply {
                write(
                    ("$method $path HTTP/1.0\r\nHost: 127.0.0.1\r\n" +
                        "Content-Type: application/json\r\nContent-Length: ${data.size}\r\n\r\n").toByteArray()
                )
                write(data)
                flush()
            }
            val text = sock.getInputStream().readBytes().toString(Charsets.UTF_8)
            val status = text.substringAfter(' ').take(3).toIntOrNull() ?: 0
            if (status !in 200..299) return null
            // HTTP/1.0: ответ без chunked, тело целиком после заголовков
            text.substringAfter("\r\n\r\n", "")
        }
    } catch (_: Exception) {
        null
    }

    // ---------- сеть и ключи ----------

    private fun b64(b: ByteArray) = Base64.encodeToString(b, Base64.NO_WRAP)

    /**
     * path - "" (новое устройство) или "/<id>" (смена ключа). Смену ключа API принимает только PATCH,
     * а его HttpURLConnection не умеет - она всегда идёт через воркер, тот принимает и POST.
     */
    private fun send(path: String, body: JSONObject, token: String? = null): JSONObject {
        if (path.isEmpty()) {
            try {
                return request(REG_DIRECT, body, token, direct = true)
            } catch (_: Exception) {
            }
        }
        return request("$REG_WORKER$path", body, token, direct = false)
    }

    private fun request(url: String, body: JSONObject, token: String?, direct: Boolean): JSONObject {
        val c = URL(url).openConnection(java.net.Proxy.NO_PROXY) as HttpURLConnection
        c.connectTimeout = if (direct) 8_000 else 15_000
        c.readTimeout = if (direct) 20_000 else 30_000
        c.doOutput = true
        c.requestMethod = "POST"
        if (direct) {
            c.setRequestProperty("User-Agent", "WARP for Android")
            c.setRequestProperty("CF-Client-Version", "a-6.35-4471")
        } else {
            // воркер пропускает только эту строку User-Agent
            c.setRequestProperty("User-Agent", "Zust/1.0")
        }
        c.setRequestProperty("Content-Type", "application/json")
        token?.let { c.setRequestProperty("Authorization", "Bearer $it") }
        try {
            c.outputStream.use { it.write(body.toString().toByteArray()) }
            when (c.responseCode) {
                in 200..299 -> {}
                429 -> throw Exception("Сервер WARP перегружен, попробуйте через несколько минут")
                else -> throw Exception("регистрация WARP не прошла: ${c.responseCode}")
            }
            return JSONObject(c.inputStream.bufferedReader().readText())
        } finally {
            c.disconnect()
        }
    }

    /** SEC1 DER с идентификатором кривой P-256: так ключ читает mihomo. */
    private fun sec1(priv: ECPrivateKey, pub: ECPublicKey): ByteArray {
        fun fixed(n: BigInteger) = n.toByteArray().let { b ->
            when {
                b.size == 32 -> b
                b.size > 32 -> b.copyOfRange(b.size - 32, b.size)
                else -> ByteArray(32 - b.size) + b
            }
        }
        val out = ByteArrayOutputStream()
        out.write(byteArrayOf(0x30, 0x77, 0x02, 0x01, 0x01, 0x04, 0x20))
        out.write(fixed(priv.s))
        out.write(byteArrayOf(0xA0.toByte(), 0x0A, 0x06, 0x08, 0x2A, 0x86.toByte(), 0x48, 0xCE.toByte(), 0x3D, 0x03, 0x01, 0x07))
        out.write(byteArrayOf(0xA1.toByte(), 0x44, 0x03, 0x42, 0x00, 0x04))
        out.write(fixed(pub.w.affineX))
        out.write(fixed(pub.w.affineY))
        return out.toByteArray()
    }
}

/** X25519 (RFC 7748) на BigInteger: системный есть только с Android 13, а ключ нужен один раз. */
object X25519 {
    private val P = BigInteger.ONE.shiftLeft(255) - BigInteger.valueOf(19)
    private val A24 = BigInteger.valueOf(121665)

    fun privateKey(): ByteArray = ByteArray(32).also { SecureRandom().nextBytes(it) }.apply {
        this[0] = (this[0].toInt() and 248).toByte()
        this[31] = ((this[31].toInt() and 127) or 64).toByte()
    }

    fun publicKey(priv: ByteArray): ByteArray = scalarMult(priv, ByteArray(32).also { it[0] = 9 })

    fun scalarMult(k: ByteArray, u: ByteArray): ByteArray {
        val kb = k.copyOf().apply {
            this[0] = (this[0].toInt() and 248).toByte()
            this[31] = ((this[31].toInt() and 127) or 64).toByte()
        }
        val scalar = le(kb)
        val x1 = le(u.copyOf().apply { this[31] = (this[31].toInt() and 127).toByte() }).mod(P)
        var x2 = BigInteger.ONE
        var z2 = BigInteger.ZERO
        var x3 = x1
        var z3 = BigInteger.ONE
        var swap = 0
        for (t in 254 downTo 0) {
            val bit = if (scalar.testBit(t)) 1 else 0
            swap = swap xor bit
            if (swap == 1) { x2 = x3.also { x3 = x2 }; z2 = z3.also { z3 = z2 } }
            swap = bit
            val a = (x2 + z2).mod(P)
            val aa = (a * a).mod(P)
            val b = (x2 - z2).mod(P)
            val bb = (b * b).mod(P)
            val e = (aa - bb).mod(P)
            val c = (x3 + z3).mod(P)
            val d = (x3 - z3).mod(P)
            val da = (d * a).mod(P)
            val cb = (c * b).mod(P)
            x3 = (da + cb).pow(2).mod(P)
            z3 = (x1 * (da - cb).pow(2)).mod(P)
            x2 = (aa * bb).mod(P)
            z2 = (e * (aa + A24 * e)).mod(P)
        }
        if (swap == 1) { x2 = x3; z2 = z3 }
        val r = (x2 * z2.modPow(P - BigInteger.valueOf(2), P)).mod(P)
        val be = r.toByteArray().let { if (it.size > 32) it.copyOfRange(it.size - 32, it.size) else ByteArray(32 - it.size) + it }
        return be.reversedArray()
    }

    private fun le(b: ByteArray) = BigInteger(1, b.reversedArray())
}
