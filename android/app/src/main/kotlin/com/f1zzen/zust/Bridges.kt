package com.f1zzen.zust

import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.InetSocketAddress
import java.net.Proxy
import java.net.Socket
import java.net.URL
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.Future
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.TimeUnit

/**
 * Мосты TOR. Порядок подключения:
 *  1. сохранённые рабочие мосты;
 *  2. свежие из сети: подборка Tor Project для России (moat), воркер Z.UST,
 *     bridges.torproject.org и открытые списки на GitHub;
 *  3. Snowflake, 4. meek (через CDN, медленно).
 * Перед запуском tor мосты проверяются на доступность по TCP: заблокированные по IP
 * и мёртвые отпадают сразу, а не за минуты ожидания внутри tor.
 * После подключения свежие мосты скачиваются уже через сам TOR (SOCKS 127.0.0.1:9050).
 */
object Bridges {
    private const val WORKER_URL = "https://api.f1zzen.lol/"
    private const val MOAT_URL = "https://bridges.torproject.org/moat/circumvention/settings"
    private const val BUILTIN_URL = "https://bridges.torproject.org/moat/circumvention/builtin"
    private val TORPROJECT = listOf("obfs4", "webtunnel", "vanilla")
        .map { "https://bridges.torproject.org/bridges?transport=$it" }

    /** Открытые списки мостов (обновляются каждые несколько часов). */
    private val LISTS = listOf(
        "https://raw.githubusercontent.com/igareck/vpn-configs-for-russia/main/TOR-BRIDGES/TOR_BRIDGES_TOP100.txt",
        "https://raw.githubusercontent.com/igareck/vpn-configs-for-russia/main/TOR-BRIDGES/TOR_BRIDGES_WEBTUNNEL.txt",
        "https://raw.githubusercontent.com/igareck/vpn-configs-for-russia/main/TOR-BRIDGES/TOR_BRIDGES_OBFS4.txt",
        // собираются с torproject.org каждые 5 минут, в *_tested - те, что недавно отвечали
        "https://raw.githubusercontent.com/scriptzteam/Tor-Bridges-Collector-v2/main/bridges/webtunnel_tested.txt",
        "https://raw.githubusercontent.com/scriptzteam/Tor-Bridges-Collector-v2/main/bridges/obfs4_tested.txt",
    )
    /** Сколько ещё ждать остальные источники, когда открытые списки уже пришли. */
    private const val GRACE_MS = 5_000L

    /** meek из Tor Browser: через CDN, держится дольше всех. */
    private const val MEEK = "meek_lite 192.0.2.20:80 url=https://1603026938.rsc.cdn77.org front=www.phpmyadmin.net utls=HelloRandomizedALPN"

    /** Snowflake из Tor Browser 16 - на случай, если свежие строки получить не удалось. */
    private val SNOWFLAKE = listOf(
        "snowflake 192.0.2.3:80 2B280B23E1107BB62ABFC40DDCC8824814F80A72 fingerprint=2B280B23E1107BB62ABFC40DDCC8824814F80A72 url=https://1098762253.rsc.cdn77.org/ fronts=app.datapacket.com,www.datapacket.com ice=stun:stun.epygi.com:3478,stun:stun.uls.co.za:3478,stun:stun.voipgate.com:3478,stun:stun.mixvoip.com:3478,stun:stun.telnyx.com:3478,stun:stun.hot-chilli.net:3478,stun:stun.fitauto.ru:3478,stun:stun.m-online.net:3478 utls-imitate=hellorandomizedalpn",
        "snowflake 192.0.2.4:80 8838024498816A039FCBBAB14E6F40A0843051FA fingerprint=8838024498816A039FCBBAB14E6F40A0843051FA url=https://1098762253.rsc.cdn77.org/ fronts=app.datapacket.com,www.datapacket.com ice=stun:stun.epygi.com:3478,stun:stun.uls.co.za:3478,stun:stun.voipgate.com:3478,stun:stun.mixvoip.com:3478,stun:stun.telnyx.com:3478,stun:stun.hot-chilli.net:3478,stun:stun.fitauto.ru:3478,stun:stun.m-online.net:3478 utls-imitate=hellorandomizedalpn",
    )

    private const val UA = "Mozilla/5.0 (Android 14; Mobile) Firefox/130.0"
    private const val PROBE_TIMEOUT_MS = 2500
    private const val PROBE_LIMIT_S = 15L
    private const val PROBE_LISTS = 300

    // строки уходят в torrc, поэтому берём только то, что точно похоже на мост
    private const val ADDR = """(?:\[[0-9a-fA-F:]+\]|\d{1,3}(?:\.\d{1,3}){3}):\d{1,5}"""
    private const val FP = "[0-9a-fA-F]{40}"
    private const val PARAM = """[A-Za-z0-9-]+=[^\s"'<>\\]+"""
    private val PATTERNS = listOf(
        Regex("obfs4 +$ADDR +$FP +cert=[A-Za-z0-9+/]+ +iat-mode=[0-2]"),
        Regex("webtunnel +$ADDR +$FP +url=https://[^\\s\"'<>\\\\]+(?: +$PARAM)*"),
        Regex("snowflake +$ADDR +$FP(?: +$PARAM)+"),
        Regex("meek_lite +$ADDR(?: +$FP)?(?: +$PARAM)+"),
        // обычный мост: только адрес и отпечаток на всю строку
        Regex("^(?:Bridge +)?$ADDR +$FP\$", RegexOption.MULTILINE),
    )

    class Found(val official: List<String>, val lists: List<String>, val snowflake: List<String>, val meek: List<String>)

    /** obfs4 / webtunnel / snowflake, пусто - обычный мост. */
    fun kind(b: String): String = b.substringBefore(' ').takeIf { it.firstOrNull()?.isLetter() == true } ?: ""

    /** Мост, который идёт в общий список (Snowflake и meek хранятся отдельно). */
    fun supported(b: String): Boolean = kind(b) != "snowflake" && kind(b) != "meek_lite" && extract(b).singleOrNull() == b

    /** Сохранённые мосты (последние рабочие и полученные через TOR). */
    fun cached(dir: File): List<String> {
        val lines = File(dir, "bridges.txt").takeIf { it.exists() }?.readLines()
            ?.map { it.trim() }?.filter { supported(it) } ?: return emptyList()
        // старые версии сохраняли адрес obfs4-моста ещё и как обычный мост
        val inner = lines.filter { kind(it) != "" }.map { it.split(' ').drop(1).take(2).joinToString(" ") }.toSet()
        return lines.filter { it !in inner }
    }

    fun save(dir: File, bridges: List<String>) {
        File(dir, "bridges.txt").writeText(bridges.filter { supported(it) }.distinct().take(200).joinToString("\n"))
    }

    fun snowflake(dir: File): List<String> =
        File(dir, "snowflake.txt").takeIf { it.exists() }?.readLines()
            ?.map { it.trim() }?.filter { kind(it) == "snowflake" && extract(it).singleOrNull() == it }
            ?.takeIf { it.isNotEmpty() } ?: SNOWFLAKE

    fun saveSnowflake(dir: File, lines: List<String>) {
        if (lines.isNotEmpty()) File(dir, "snowflake.txt").writeText(lines.distinct().joinToString("\n"))
    }

    fun meek(dir: File): List<String> =
        File(dir, "meek.txt").takeIf { it.exists() }?.readLines()
            ?.map { it.trim() }?.filter { kind(it) == "meek_lite" && extract(it).singleOrNull() == it }
            ?.takeIf { it.isNotEmpty() } ?: listOf(MEEK)

    fun saveMeek(dir: File, lines: List<String>) {
        if (lines.isNotEmpty()) File(dir, "meek.txt").writeText(lines.distinct().joinToString("\n"))
    }

    fun forget(dir: File) {
        File(dir, "bridges.txt").delete()
        File(dir, "snowflake.txt").delete()
        File(dir, "meek.txt").delete()
    }

    /** Все мосты из текста: страница bridges.torproject.org, список с GitHub, ответ воркера. */
    private fun extract(text: String): List<String> {
        val t = text.replace("&#43;", "+").replace("&amp;", "&").replace("&quot;", "\"")
            .replace("<br />", "\n").replace("<br>", "\n")
        return PATTERNS.flatMap { p ->
            p.findAll(t).map { it.value.trim().removePrefix("Bridge").trim().split(Regex("\\s+")).joinToString(" ") }.toList()
        }
    }

    /** Скачать мосты из всех источников сразу. [viaTor] - через SOCKS работающего TOR. */
    fun fetch(log: (String) -> Unit, viaTor: Boolean = false): Found {
        val proxy = if (viaTor) Proxy(Proxy.Type.SOCKS, InetSocketAddress("127.0.0.1", 9050)) else Proxy.NO_PROXY
        val tag = if (viaTor) "через TOR" else "напрямую"
        val pool = Executors.newFixedThreadPool(12)
        // без TOR заблокированные источники висят до таймаута; когда списки уже есть, их не ждём
        val late = AtomicBoolean(false)
        fun source(name: String, block: () -> List<String>) = pool.submit<List<String>> {
            try {
                block().also { if (!late.get()) log("$name ($tag): ${it.size}") }
            } catch (e: Exception) {
                if (!late.get()) log("$name ($tag): не удалось (${e.message})")
                emptyList()
            }
        }
        try {
            val moat = source("Мосты Tor Project для России") {
                val json = JSONObject(request(MOAT_URL, proxy, UA, """{"country":"ru"}"""))
                val settings = json.optJSONArray("settings") ?: return@source emptyList()
                (0 until settings.length()).flatMap { i ->
                    val arr = settings.getJSONObject(i).optJSONObject("bridges")?.optJSONArray("bridge_strings")
                    if (arr == null) emptyList() else (0 until arr.length()).flatMap { extract(arr.getString(it)) }
                }
            }
            val worker = source("Мосты от воркера") {
                // воркер пропускает только эту строку User-Agent
                val arr = JSONObject(request(WORKER_URL, proxy, "Zust/1.0")).optJSONArray("bridges")
                if (arr == null) emptyList() else (0 until arr.length()).flatMap { extract(arr.getString(it)) }
            }
            val builtin = source("Snowflake и meek из Tor Browser") {
                val json = JSONObject(request(BUILTIN_URL, proxy, UA))
                listOf("snowflake", "meek").flatMap { k ->
                    val arr = json.optJSONArray(k)
                    if (arr == null) emptyList() else (0 until arr.length()).flatMap { extract(arr.getString(it)) }
                }
            }
            val direct = source("Мосты с torproject.org") {
                TORPROJECT.map { url -> pool.submit<List<String>> { runCatching { extract(request(url, proxy, UA)) }.getOrDefault(emptyList()) } }
                    .flatMap { it.get() }.ifEmpty { throw RuntimeException("нет ответа") }
            }
            // большие списки через TOR не качаем: там хватает официальных
            val lists = if (viaTor) null else source("Открытые списки мостов") {
                LISTS.map { url -> pool.submit<List<String>> { runCatching { extract(request(url, proxy, UA)) }.getOrDefault(emptyList()) } }
                    .flatMap { it.get() }.ifEmpty { throw RuntimeException("нет ответа") }
            }
            val open = lists?.get().orEmpty().distinct()
            val deadline = if (open.isEmpty()) Long.MAX_VALUE else System.currentTimeMillis() + GRACE_MS
            fun wait(f: Future<List<String>>, name: String): List<String> = try {
                f.get(maxOf(1, deadline - System.currentTimeMillis()), TimeUnit.MILLISECONDS)
            } catch (_: TimeoutException) {
                log("$name ($tag): не ответил вовремя")
                emptyList()
            }
            val official = (wait(moat, "Мосты Tor Project для России") + wait(worker, "Мосты от воркера") +
                wait(direct, "Мосты с torproject.org") + wait(builtin, "Snowflake и meek из Tor Browser")).distinct()
            late.set(true)
            return Found(
                official.filter { supported(it) },
                open.filter { supported(it) && it !in official },
                (official + open).filter { kind(it) == "snowflake" },
                (official + open).filter { kind(it) == "meek_lite" },
            )
        } finally {
            pool.shutdownNow()
        }
    }

    /** Куда на самом деле идёт соединение моста: у webtunnel это сайт из url. */
    private fun target(b: String): InetSocketAddress? {
        val parts = b.split(' ')
        val hostPort = when (kind(b)) {
            "webtunnel" -> {
                val url = parts.firstOrNull { it.startsWith("url=") }?.removePrefix("url=") ?: return null
                val u = runCatching { URL(url) }.getOrNull() ?: return null
                return InetSocketAddress(u.host, if (u.port > 0) u.port else 443)
            }
            "obfs4" -> parts.getOrNull(1)
            else -> parts.firstOrNull()
        } ?: return null
        val port = hostPort.substringAfterLast(':').toIntOrNull() ?: return null
        return InetSocketAddress(hostPort.substringBeforeLast(':').trim('[', ']'), port)
    }

    /**
     * Оставляет мосты, до которых есть TCP-соединение: сначала быстрые,
     * webtunnel и obfs4 вперемешку. Из больших списков берётся случайная часть.
     */
    fun probe(bridges: List<String>): List<String> {
        if (bridges.isEmpty()) return bridges
        val pool = Executors.newFixedThreadPool(48)
        try {
            val tasks = bridges.shuffled().take(PROBE_LISTS).map { b ->
                Callable<Pair<String, Long>?> {
                    val started = System.nanoTime()
                    try {
                        val addr = target(b) ?: return@Callable null
                        Socket().use { it.connect(addr, PROBE_TIMEOUT_MS) }
                        b to System.nanoTime() - started
                    } catch (_: Exception) {
                        null
                    }
                }
            }
            val alive = pool.invokeAll(tasks, PROBE_LIMIT_S, TimeUnit.SECONDS)
                .mapNotNull { f -> if (f.isCancelled) null else runCatching { f.get() }.getOrNull() }
                .sortedBy { it.second }.map { it.first }
            // два webtunnel, один obfs4, обычные - в конце
            val wt = ArrayDeque(alive.filter { kind(it) == "webtunnel" })
            val ob = ArrayDeque(alive.filter { kind(it) == "obfs4" })
            val out = ArrayList<String>(alive.size)
            while (wt.isNotEmpty() || ob.isNotEmpty()) {
                wt.removeFirstOrNull()?.let { out += it }
                wt.removeFirstOrNull()?.let { out += it }
                ob.removeFirstOrNull()?.let { out += it }
            }
            return out + alive.filter { kind(it) == "" }
        } finally {
            pool.shutdownNow()
        }
    }

    private fun request(url: String, proxy: Proxy, ua: String, body: String? = null): String {
        val c = URL(url).openConnection(proxy) as HttpURLConnection
        c.connectTimeout = 10_000
        c.readTimeout = 15_000
        c.setRequestProperty("User-Agent", ua)
        c.setRequestProperty("Accept-Language", "ru-RU,ru;q=0.9,en;q=0.8")
        try {
            if (body != null) {
                c.requestMethod = "POST"
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/vnd.api+json")
                c.outputStream.use { it.write(body.toByteArray()) }
            }
            if (c.responseCode != 200) throw RuntimeException("HTTP ${c.responseCode}")
            return c.inputStream.bufferedReader().readText()
        } finally {
            c.disconnect()
        }
    }
}
