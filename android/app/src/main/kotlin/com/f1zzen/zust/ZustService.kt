package com.f1zzen.zust

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.TrafficStats
import android.net.VpnService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread

/**
 * Всё, что должно жить без открытого приложения: TOR, подбор мостов и VPN.
 * Работает как foreground-сервис с уведомлением - иначе Android (особенно Xiaomi,
 * Huawei, Samsung) убивает процесс, как только приложение свёрнуто.
 *
 * Режимы: "proxy" - только SOCKS 127.0.0.1:9050 (Telegram и т.п.), "vpn" - весь трафик
 * выбранных приложений (tun → hev-socks5-tunnel → SOCKS). SOCKS даёт TOR или WARP (mihomo).
 */
class ZustService : VpnService() {

    // ---------- состояние, общее с интерфейсом ----------
    companion object {
        const val ACTION_START = "com.f1zzen.zust.START"
        const val ACTION_STOP = "com.f1zzen.zust.STOP"
        private const val CHANNEL = "zust_status"
        private const val NOTIFY_ID = 1
        private const val MAX_LOG = 400
        /** Нет нового прогресса столько времени - мосты не работают, берём следующие. */
        private const val STALL_MS = 40_000L
        /** Snowflake сначала ищет посредника - ему нужно больше времени. */
        private const val STALL_SNOWFLAKE_MS = 120_000L
        /** на 0% мосты даже не соединились - ждать дольше незачем */
        private const val STALL_ZERO_MS = 25_000L
        /** после 25% tor качает список узлов сети: через медленный мост это бывает долго */
        private const val STALL_CONSENSUS_MS = 90_000L
        /** обычная пачка: если за это время не дошли до половины, берём следующую */
        private const val BATCH_LIMIT_MS = 100_000L
        private const val RUN_LIMIT_MS = 240_000L
        private const val BATCH = 10
        /** Сколько раз пробуем сохранённые и свежие мосты, прежде чем идти дальше. */
        private const val SAVED_BATCHES = 2
        private const val FRESH_BATCHES = 4

        /** 0 - выключен, 1 - подключение, 2 - работает */
        @Volatile var state = 0; private set
        @Volatile var progress = 0; private set
        @Volatile var mode = "proxy"; private set
        /** "warp" или "tor" */
        @Volatile var engine = "warp"; private set
        /** Строки журнала со временем в начале: "12:40:20 текст". */
        val logs = ArrayList<String>()
        @Volatile private var lastLine = ""
        private val clock = java.text.SimpleDateFormat("HH:mm:ss", java.util.Locale.US)
        val listeners = CopyOnWriteArrayList<(Map<String, Any>) -> Unit>()
        private val main = Handler(Looper.getMainLooper())

        /** Трафик приложения (tor и мосты идут от его имени) на момент включения. */
        @Volatile private var rx0 = 0L
        @Volatile private var tx0 = 0L

        private fun uidBytes(rx: Boolean): Long {
            val uid = android.os.Process.myUid()
            return (if (rx) TrafficStats.getUidRxBytes(uid) else TrafficStats.getUidTxBytes(uid)).coerceAtLeast(0)
        }

        fun snapshot(): Map<String, Any> = mapOf(
            "state" to state, "progress" to progress, "mode" to mode, "engine" to engine,
            "log" to lastLine,
            "rx" to if (state == 0) 0L else (uidBytes(true) - rx0).coerceAtLeast(0),
            "tx" to if (state == 0) 0L else (uidBytes(false) - tx0).coerceAtLeast(0),
        )

        /** Пока включено - раз в секунду свежий трафик для интерфейса и кнопки в шторке. */
        private val tick = object : Runnable {
            override fun run() {
                if (state == 0) return
                publish()
                main.postDelayed(this, 1000)
            }
        }

        private fun publish(extra: Map<String, Any> = emptyMap()) {
            val event = snapshot() + extra
            main.post { listeners.forEach { it(event) } }
        }

        /** Движок (WARP или TOR) берётся из настроек: его сохраняют start и saveMode. */
        fun start(ctx: Context, mode: String, apps: List<String>) {
            val engine = ctx.getSharedPreferences("zust", Context.MODE_PRIVATE).getString("engine", "warp")
            val i = Intent(ctx, ZustService::class.java).setAction(ACTION_START)
                .putExtra("mode", mode).putExtra("engine", engine).putStringArrayListExtra("apps", ArrayList(apps))
            if (Build.VERSION.SDK_INT >= 26) ctx.startForegroundService(i) else ctx.startService(i)
        }

        fun stop(ctx: Context) {
            ctx.startService(Intent(ctx, ZustService::class.java).setAction(ACTION_STOP))
        }
    }

    private var tor: Process? = null
    private var mihomo: Process? = null
    private var tun: ParcelFileDescriptor? = null
    private var hevThread: Thread? = null
    private var apps: List<String> = emptyList()
    /** Растёт при каждой остановке: старые потоки видят это и завершаются. */
    @Volatile private var generation = 0
    @Volatile private var lastProgressAt = 0L

    private val dir by lazy { File(filesDir, "tor").apply { mkdirs() } }
    private val libDir by lazy { applicationInfo.nativeLibraryDir }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                shutdown("Остановлено")
                stopForegroundCompat()
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_START -> {
                mode = intent.getStringExtra("mode") ?: "proxy"
                engine = intent.getStringExtra("engine") ?: "warp"
                apps = intent.getStringArrayListExtra("apps") ?: arrayListOf()
                goForeground()
                if (state == 0) launch()
            }
            // перезапуск системой после убийства процесса: поднимаемся заново с теми же настройками
            null -> {
                val p = getSharedPreferences("zust", MODE_PRIVATE)
                mode = p.getString("mode", "vpn") ?: "vpn"
                engine = p.getString("engine", "warp") ?: "warp"
                apps = p.getStringSet("apps", emptySet())?.toList() ?: emptyList()
                goForeground()
                if (state == 0) launch()
            }
        }
        return START_STICKY
    }

    override fun onRevoke() {
        // VPN отключили из настроек системы или включили другой VPN
        log("VPN отключён системой")
        shutdown("VPN отключён")
        stopForegroundCompat()
        stopSelf()
    }

    override fun onDestroy() {
        shutdown(null)
        super.onDestroy()
    }

    // ---------- логи ----------

    private fun log(line: String) {
        android.util.Log.i("Z.UST", line)
        val entry = "${synchronized(clock) { clock.format(java.util.Date()) }} $line"
        synchronized(logs) {
            logs += entry
            if (logs.size > MAX_LOG) logs.subList(0, logs.size - MAX_LOG).clear()
        }
        lastLine = line
        publish(mapOf("line" to line, "entry" to entry))
    }

    private fun setState(s: Int, p: Int = progress) {
        state = s; progress = p
        publish()
        updateNotification()
    }

    // ---------- TOR ----------

    private fun launch() {
        val gen = ++generation
        rx0 = uidBytes(true)
        tx0 = uidBytes(false)
        setState(1, 0)
        main.removeCallbacks(tick)
        main.post(tick)
        if (engine == "warp") {
            thread(name = "zust-warp") { runWarp(gen) }
            return
        }
        thread(name = "zust-tor") {
            try {
                prepareFiles()
                fun attempt(bridges: List<String>, batches: Int): Boolean {
                    for (batch in bridges.chunked(BATCH).take(batches)) {
                        if (gen != generation) return true
                        log("Подключаюсь через ${batch.size} мост(ов)…")
                        if (runTor(gen, batch, quick = true)) return true
                    }
                    return gen != generation
                }
                // 1. сохранённые мосты - только те, что сейчас отвечают
                val saved = Bridges.cached(dir)
                val known = Bridges.probe(saved)
                log(if (saved.isEmpty()) "Сохранённых мостов нет" else "Сохранённых мостов: ${saved.size}, отвечают: ${known.size}")
                if (attempt(known, SAVED_BATCHES)) return@thread

                // 2. свежие из сети
                log("Получаю мосты…")
                val found = Bridges.fetch(::log)
                Bridges.saveSnowflake(dir, found.snowflake)
                Bridges.saveMeek(dir, found.meek)
                val tried = known.take(BATCH * SAVED_BATCHES).toSet()
                val fresh = (Bridges.probe(found.official) + Bridges.probe(found.lists)).filter { it !in tried }
                log("Найдено мостов: ${found.official.size + found.lists.size}, отвечают: ${fresh.size}")
                if (attempt(fresh, FRESH_BATCHES)) return@thread

                // 3. Snowflake
                log("Мосты не подошли. Пробую Snowflake (может занять пару минут)…")
                if (runTor(gen, Bridges.snowflake(dir), STALL_SNOWFLAKE_MS) || gen != generation) return@thread

                // 4. meek: через CDN, медленно, но блокируют его редко
                log("Пробую meek - запасной путь через CDN, работает медленно…")
                if (runTor(gen, Bridges.meek(dir), STALL_SNOWFLAKE_MS) || gen != generation) return@thread

                log("meek не подключился - пробую без мостов")
                if (runTor(gen, emptyList()) || gen != generation) return@thread
                log("Не удалось подключиться. Проверьте интернет и попробуйте позже.")
                main.post { shutdown("Не подключилось"); stopForegroundCompat(); stopSelf() }
            } catch (e: Exception) {
                log("Ошибка: ${e.message}")
                if (gen == generation) main.post { shutdown("Ошибка"); stopForegroundCompat(); stopSelf() }
            }
        }
    }

    /** Запускает tor с этими мостами. true - подключился (tor продолжает работать). */
    private fun runTor(gen: Int, bridges: List<String>, stallMs: Long = STALL_MS, quick: Boolean = false): Boolean {
        killTor()
        val torrc = File(dir, "torrc")
        torrc.writeText(config(bridges))
        val p = ProcessBuilder("$libDir/libtor.so", "-f", torrc.absolutePath)
            .directory(dir).redirectErrorStream(true).start()
        tor = p
        lastProgressAt = System.currentTimeMillis()
        val startedAt = lastProgressAt
        progress = 0
        publish()
        val bootstrap = Regex("""Bootstrapped (\d+)%""")
        val reader = thread(name = "zust-tor-log") {
            try {
                p.inputStream.bufferedReader().forEachLine { raw ->
                    val line = raw.substringAfter("] ", raw)
                    bootstrap.find(line)?.let {
                        val pct = it.groupValues[1].toInt()
                        if (pct > progress) { progress = pct; lastProgressAt = System.currentTimeMillis() }
                        publish()
                    }
                    log(line)
                }
            } catch (_: Exception) {
            }
        }
        // ждём 100%, смерти процесса или зависания
        while (gen == generation) {
            Thread.sleep(500)
            if (progress >= 100) {
                log("TOR подключён")
                if (bridges.isNotEmpty()) Bridges.save(dir, bridges + Bridges.cached(dir))
                onConnected(gen)
                return true
            }
            if (!p.isAlive) {
                reader.join(1000)
                log("tor завершился (код ${p.exitValue()})")
                return false
            }
            val now = System.currentTimeMillis()
            val stall = when {
                progress == 0 && quick -> STALL_ZERO_MS
                progress >= 25 -> maxOf(stallMs, STALL_CONSENSUS_MS)
                else -> stallMs
            }
            val limit = if (quick && progress < 50) BATCH_LIMIT_MS else RUN_LIMIT_MS
            if (now - lastProgressAt > stall || now - startedAt > limit) {
                log(if (now - lastProgressAt > stall) "Подключение зависло на ${progress}% - пробую другие мосты"
                    else "Подключение идёт слишком долго - пробую другие мосты")
                killTor()
                return false
            }
        }
        return false
    }

    private fun onConnected(gen: Int) {
        if (mode == "vpn") startVpn()
        setState(2, 100)
        // этап 2: свежие мосты через сам TOR - для следующих подключений
        thread(name = "zust-bridges") {
            Thread.sleep(5_000)
            if (gen != generation) return@thread
            val found = Bridges.fetch(::log, viaTor = true)
            val fresh = found.official
            Bridges.saveSnowflake(dir, found.snowflake)
            Bridges.saveMeek(dir, found.meek)
            if (fresh.isNotEmpty() && gen == generation) {
                Bridges.save(dir, Bridges.cached(dir).take(BATCH) + fresh)
                log("Сохранено ${fresh.size} свежих мостов для следующего подключения")
            }
        }
    }

    private fun config(bridges: List<String>) = buildString {
        val data = File(dir, "data").apply { mkdirs() }
        appendLine("SocksPort 127.0.0.1:9050")
        appendLine("DataDirectory ${data.absolutePath}")
        appendLine("GeoIPFile ${dir.absolutePath}/geoip")
        appendLine("GeoIPv6File ${dir.absolutePath}/geoip6")
        appendLine("PidFile ${dir.absolutePath}/tor.pid")
        // tor завершится сам, если процесс Z.UST умер (без "осиротевшего" tor)
        appendLine("__OwningControllerProcess ${android.os.Process.myPid()}")
        appendLine("ClientTransportPlugin obfs4,webtunnel,meek_lite exec $libDir/liblyrebird.so")
        if (bridges.any { Bridges.kind(it) == "snowflake" }) {
            appendLine("ClientTransportPlugin snowflake exec $libDir/liblyrebird.so")
        }
        if (bridges.isNotEmpty()) {
            appendLine("UseBridges 1")
            appendLine("UpdateBridgesFromAuthority 0")
            bridges.forEach { appendLine("Bridge $it") }
        }
        appendLine("AvoidDiskWrites 1")
        appendLine("SafeLogging 1")
        appendLine("ClientOnly 1")
        appendLine("KeepalivePeriod 30")
        appendLine("Log notice stdout")
    }

    private fun prepareFiles() {
        for (name in listOf("geoip", "geoip6")) {
            val out = File(dir, name)
            if (out.exists() && out.length() > 0) continue
            assets.open("flutter_assets/assets/common/data/$name").use { inp ->
                out.outputStream().use { inp.copyTo(it) }
            }
        }
    }

    private fun killTor() {
        tor?.let { p ->
            p.destroy()
            if (!p.waitForTimeout(3000)) p.destroyForcibly()
        }
        tor = null
        // tor, оставшийся от прошлого запуска (приложение упало)
        val pid = File(dir, "tor.pid").takeIf { it.exists() }?.readText()?.trim()?.toIntOrNull()
        if (pid != null && pid != android.os.Process.myPid()) {
            try { android.os.Process.killProcess(pid) } catch (_: Exception) {}
            File(dir, "tor.pid").delete()
        }
    }

    private fun Process.waitForTimeout(ms: Long): Boolean {
        val end = System.currentTimeMillis() + ms
        while (System.currentTimeMillis() < end) {
            if (!isAlive) return true
            Thread.sleep(50)
        }
        return !isAlive
    }

    // ---------- WARP ----------

    private val warpDir by lazy { File(filesDir, "warp").apply { mkdirs() } }

    private fun runWarp(gen: Int) {
        val remote = java.util.concurrent.atomic.AtomicBoolean(false)
        val loader = thread(name = "zust-warp-masks") { remote.set(Warp.loadMasks(this, warpDir)) }
        var offerTor = false
        try {
            val account = try {
                Warp.account(warpDir, ::log)
            } catch (e: Exception) {
                // регистрация не прошла - скорее всего, Cloudflare недоступен из этой сети
                offerTor = true
                throw e
            }
            loader.join(6_000)
            if (gen != generation) return
            var r = connectWarp(gen, account)
            if (r == WarpResult.EXITED && remote.get()) {
                log("Маски из gist не подошли, использую встроенные")
                Warp.useBuiltinMasks()
                r = connectWarp(gen, account)
            }
            if (r == WarpResult.OK || gen != generation) return
            if (r == WarpResult.TIMEOUT) {
                offerTor = true
                log("WARP не подключился: ни один протокол не ответил")
            }
        } catch (e: Exception) {
            if (gen != generation) return
            log("Ошибка WARP: ${e.message}")
        }
        main.post {
            if (gen == generation) {
                shutdown("Не подключилось")
                if (offerTor) publish(mapOf("warp_failed" to true))
                stopForegroundCompat()
                stopSelf()
            }
        }
    }

    private enum class WarpResult { OK, EXITED, TIMEOUT }

    private fun connectWarp(gen: Int, account: Warp.Account): WarpResult {
        File(warpDir, "config.yaml").writeText(Warp.config(this, account))
        killMihomo()
        val p = ProcessBuilder("$libDir/libmihomo.so", "-d", warpDir.absolutePath)
            .directory(warpDir).redirectErrorStream(true).start()
        mihomo = p
        thread(name = "zust-warp-log") {
            val msg = Regex("""level=(error|fatal) msg="(.*)"""")
            try {
                // предупреждения mihomo - каждое неудачное соединение, в журнал только ошибки
                p.inputStream.bufferedReader().forEachLine { line ->
                    msg.find(line)?.let { log("mihomo: ${it.groupValues[2]}") }
                }
            } catch (_: Exception) {
            }
        }
        log("Подключаюсь к WARP…")
        val deadline = System.currentTimeMillis() + 45_000
        while (gen == generation && System.currentTimeMillis() < deadline) {
            if (!p.isAlive) {
                log("mihomo завершился (код ${p.exitValue()})")
                return WarpResult.EXITED
            }
            // проверка всех протоколов сразу: до неё весь трафик шёл бы в первый, даже мёртвый
            if (Warp.testGroup() && warpReady()) {
                log("WARP подключён")
                if (mode == "vpn") startVpn()
                setState(2, 100)
                watchWarp(gen, p)
                watchNetwork(gen)
                watchHealth(gen)
                Warp.current()?.let { if (gen == generation) log("Протокол: $it") }
                return WarpResult.OK
            }
            Thread.sleep(1000)
        }
        return WarpResult.TIMEOUT
    }

    /** Проверочный адрес открывается через прокси - значит, хотя бы один выход WARP жив. */
    private fun warpReady(): Boolean = try {
        val proxy = java.net.Proxy(java.net.Proxy.Type.SOCKS, java.net.InetSocketAddress("127.0.0.1", 9050))
        val c = java.net.URL(Warp.CHECK_URL).openConnection(proxy) as java.net.HttpURLConnection
        c.connectTimeout = 5000
        c.readTimeout = 5000
        try { c.responseCode == 204 } finally { c.disconnect() }
    } catch (_: Exception) {
        false
    }

    /** mihomo упал после подключения - выключаемся, а не показываем "работает". */
    private fun watchWarp(gen: Int, p: Process) = thread(name = "zust-warp-watch") {
        p.waitFor()
        if (gen != generation) return@thread
        log("mihomo остановился (код ${p.exitValue()})")
        main.post { if (gen == generation) { shutdown("WARP отключился"); stopForegroundCompat(); stopSelf() } }
    }

    private var netCallback: android.net.ConnectivityManager.NetworkCallback? = null
    @Volatile private var lastReloadAt = 0L

    /** Smart-switch: mihomo заново открывает соединения и выбирает живой протокол. */
    private fun reconnectWarp(reason: String) {
        val gen = generation
        lastReloadAt = System.currentTimeMillis()
        thread(name = "zust-warp-reload") {
            if (!Warp.reload() || gen != generation) return@thread
            log("$reason - WARP переподключён" + (Warp.current()?.let { " ($it)" } ?: ""))
        }
    }

    private val reloadWarp = Runnable { reconnectWarp("Сеть сменилась") }

    /** Раз в 20 с проверка через WARP; две неудачи подряд - переподключение, не чаще раза в 45 с. */
    private fun watchHealth(gen: Int) = thread(name = "zust-warp-health") {
        var fails = 0
        while (gen == generation) {
            Thread.sleep(20_000)
            if (gen != generation) break
            fails = if (warpReady()) 0 else fails + 1
            if (fails >= 2 && System.currentTimeMillis() - lastReloadAt > 45_000) {
                fails = 0
                reconnectWarp("Соединение нестабильно")
            }
        }
    }

    /**
     * Wi-Fi ↔ мобильная сеть: без переподключения WARP молча перестаёт работать. Следим за
     * физическими сетями (без VPN): пропала или появилась любая - переподключаемся.
     */
    private fun watchNetwork(gen: Int) {
        val cm = getSystemService(android.net.ConnectivityManager::class.java)
        val request = android.net.NetworkRequest.Builder()
            .addCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .addCapability(android.net.NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
            .build()
        val cb = object : android.net.ConnectivityManager.NetworkCallback() {
            private val known = HashSet<android.net.Network>()
            private fun changed() {
                if (gen != generation) return
                main.removeCallbacks(reloadWarp)
                main.postDelayed(reloadWarp, 1500)
            }
            override fun onAvailable(network: android.net.Network) {
                // при регистрации приходят уже подключённые сети - это не смена
                if (known.add(network) && !registering) changed()
            }
            override fun onLost(network: android.net.Network) {
                if (known.remove(network)) changed()
            }
        }
        try {
            registering = true
            cm.registerNetworkCallback(request, cb)
            netCallback = cb
            main.postDelayed({ registering = false }, 1000)
        } catch (e: Exception) {
            log("Не удалось следить за сменой сети: ${e.message}")
        }
    }

    @Volatile private var registering = false

    private fun unwatchNetwork() {
        main.removeCallbacks(reloadWarp)
        netCallback?.let {
            try { getSystemService(android.net.ConnectivityManager::class.java).unregisterNetworkCallback(it) } catch (_: Exception) {}
        }
        netCallback = null
    }

    private fun killMihomo() {
        mihomo?.let { p ->
            p.destroy()
            if (!p.waitForTimeout(3000)) p.destroyForcibly()
        }
        mihomo = null
    }

    // ---------- VPN ----------

    private fun startVpn() {
        val b = Builder()
            .setSession("Z.UST")
            .setMtu(8500)
            .addAddress("198.18.0.1", 32)
            .addRoute("0.0.0.0", 0)
            .addAddress("fc00::1", 128)
            .addRoute("::", 0)
            // DNS отвечает сам hev (mapdns): выдаёт "фейковые" адреса, а имя сайта
            // уходит в TOR - сайты открываются, хотя TOR не умеет UDP
            .addDnsServer("198.18.0.2")
        // либо только выбранные приложения, либо все кроме Z.UST (смешивать нельзя)
        val chosen = apps.filter { it != packageName }
        if (chosen.isNotEmpty()) {
            chosen.forEach { pkg ->
                try { b.addAllowedApplication(pkg) } catch (_: Exception) { log("Приложение не найдено: $pkg") }
            }
        } else {
            try { b.addDisallowedApplication(packageName) } catch (_: Exception) {}
        }
        val fd = b.establish() ?: run { log("VPN не разрешён - откройте Z.UST и подтвердите"); return }
        tun = fd
        val conf = File(cacheDir, "hev.yml").apply {
            writeText(
                """
                tunnel:
                  mtu: 8500
                  ipv4: 198.18.0.1
                  ipv6: 'fc00::1'
                socks5:
                  port: 9050
                  address: 127.0.0.1
                  udp: 'udp'
                mapdns:
                  address: 198.18.0.2
                  port: 53
                  network: 100.64.0.0
                  netmask: 255.192.0.0
                  cache-size: 10000
                misc:
                  task-stack-size: 81920
                  log-level: warn
                """.trimIndent()
            )
        }
        hevThread = thread(name = "zust-hev") {
            val r = HevWrapper().startTunnel(conf.absolutePath, fd.fd)
            log("Туннель остановлен (код $r)")
        }
        log(if (chosen.isEmpty()) "VPN включён для всех приложений" else "VPN включён для ${chosen.size} приложений")
    }

    private fun stopVpn() {
        if (hevThread != null) {
            try { HevWrapper().stopTunnel() } catch (_: Exception) {}
            hevThread?.join(2000)
            hevThread = null
        }
        try { tun?.close() } catch (_: Exception) {}
        tun = null
    }

    private fun shutdown(reason: String?) {
        generation++
        stopVpn()
        unwatchNetwork()
        killTor()
        killMihomo()
        if (state != 0) {
            reason?.let { log(it) }
            setState(0, 0)
        }
    }

    // ---------- уведомление ----------

    private fun goForeground() {
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CHANNEL) == null) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "Состояние Z.UST", NotificationManager.IMPORTANCE_LOW)
                    .apply { setShowBadge(false) }
            )
        }
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(NOTIFY_ID, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(NOTIFY_ID, notification())
        }
    }

    private fun updateNotification() {
        if (state == 0) return
        getSystemService(NotificationManager::class.java).notify(NOTIFY_ID, notification())
    }

    private fun notification(): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE
        )
        val stop = PendingIntent.getService(
            this, 1, Intent(this, ZustService::class.java).setAction(ACTION_STOP), PendingIntent.FLAG_IMMUTABLE
        )
        val text = when (state) {
            2 -> "${if (engine == "warp") "WARP" else "TOR"} работает · " +
                if (mode == "vpn") "VPN" else "прокси 127.0.0.1:9050"
            1 -> "Подключение… $progress%"
            else -> "Запуск…"
        }
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        b.setSmallIcon(R.drawable.ic_stat_zust)
            .setContentTitle("Z.UST")
            .setContentText(text)
            .setContentIntent(open)
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, "Остановить", stop).build())
        if (state == 1) b.setProgress(100, progress, progress == 0)
        return b.build()
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE) else @Suppress("DEPRECATION") stopForeground(true)
    }
}
