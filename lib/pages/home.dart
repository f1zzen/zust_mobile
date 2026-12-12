import 'package:flutter/material.dart';
import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets/motion.dart';
import '../widgets/power.dart';
import '../widgets/ui.dart';
import 'apps.dart';
import 'logs.dart';
import 'proxies.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  bool batteryWarn = false;
  Map<String, Object> dns = const {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkBattery();
    _checkDns();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // вернулись из настроек батареи - проверяем ещё раз
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _checkBattery();
      _checkDns();
    }
  }

  Future<void> _checkDns() async {
    final d = await zust.dnsStatus();
    if (mounted) setState(() => dns = d);
  }

  /// Выбор DNS: Comss, malw или выключить - как на ПК.
  Future<void> _dns(BuildContext context) async {
    final t = ZThemeScope.of(context);
    final current = dns['current'] as String? ?? '';
    final id = await showZSheet<String>(
      context,
      isScrollControlled: false,
      ZThemeScope(
        theme: t,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                  child: Text(
                    t.t('DNS'),
                    style: TextStyle(
                      fontFamily: t.headingFont,
                      fontSize: 20,
                      fontWeight: t.headingWeight,
                      color: t.onSurface,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  child: Text(
                    'Открывают ChatGPT, Claude, Copilot и другие сервисы, недоступные из России. Работают без TOR.',
                    style: TextStyle(fontSize: 12, color: t.onSurfaceVariant),
                  ),
                ),
                for (final (id, name, hint) in const [
                  ('comss', 'Comss.one', 'Ещё и убирает рекламу'),
                  ('malw', 'dns.malw.link', 'Больше сервисов Google: Gemini и др.'),
                  ('', 'Выключить', 'Вернуть прежний DNS'),
                ])
                  ListTile(
                    onTap: () => Navigator.pop(context, id),
                    title: Text(name, style: TextStyle(color: t.onSurface)),
                    subtitle: Text(hint, style: TextStyle(fontSize: 12, color: t.onSurfaceVariant)),
                    trailing: id == current ? Icon(Icons.check_rounded, color: t.primary) : null,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (id == null || id == current) return;
    final r = await zust.dnsSet(id);
    if (r != 'manual') return _checkDns();
    if (!context.mounted) return;
    final host = {'comss': 'dns.comss.one', 'malw': 'dns.malw.link'}[id];
    showZDialog(
      context,
      (_) => AlertDialog(
        backgroundColor: t.surface,
        title: Text(host == null ? 'Выключить DNS' : 'Включить DNS', style: TextStyle(color: t.onSurface)),
        content: Text(
          host == null
              ? 'В открывшихся настройках найдите "Частный DNS" (обычно в "Сеть и интернет" или "Подключения" → '
                    '"Другие настройки") и выберите "Автоматически".'
              : 'Адрес $host уже скопирован.\n\n'
                    'В открывшихся настройках найдите "Частный DNS" (обычно в "Сеть и интернет" или "Подключения" → '
                    '"Другие настройки"), выберите "Имя хоста поставщика" и вставьте адрес.',
          style: TextStyle(color: t.onSurface, height: 1.4),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Понятно'))],
      ),
    );
  }

  Future<void> _checkBattery() async {
    try {
      final b = await zust.batteryOptimized();
      if (mounted) setState(() => batteryWarn = b);
    } catch (_) {}
  }

  void _toggle() {
    if (zust.state == TorState.off && !zust.pending) {
      zust.start(vpn: prefs.vpn, engine: prefs.engine, apps: prefs.apps);
    } else {
      zust.stop();
    }
  }

  void _busy(BuildContext context) {
    zToast(context, 'Сначала отключите Z.UST');
  }

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([zust, prefs]),
      builder: (context, _) {
        final st = zust.pending && zust.state == TorState.off ? 1 : zust.state.index;
        final status = switch (st) {
          2 => prefs.vpn ? '${prefs.engineName} работает · VPN' : '${prefs.engineName} работает',
          1 => zust.progress > 0 ? 'Подключение · ${zust.progress}%' : 'Подключение…',
          _ => 'Выключено',
        };
        final hint = switch (st) {
          2 =>
            prefs.vpn
                ? (prefs.apps.isEmpty
                      ? 'Весь трафик идёт через ${prefs.engineName}'
                      : 'Через ${prefs.engineName}: ${prefs.apps.length} прил.')
                : 'Прокси SOCKS5 · 127.0.0.1:9050',
          1 => zust.lastLog.isEmpty ? 'Запуск…' : zust.lastLog,
          _ => 'Нажмите, чтобы подключиться',
        };
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 120),
          children: [
            Text(
              t.mono ? 'z.ust' : 'Z.UST',
              textAlign: t.leftAligned ? TextAlign.left : TextAlign.center,
              style: TextStyle(
                fontFamily: t.headingFont,
                fontSize: t.displaySize,
                fontWeight: t.headingWeight,
                color: t.onSurface,
                letterSpacing: t.m3e ? -.5 : 0,
              ),
            ),
            const SizedBox(height: 28),
            Center(
              child: PowerButton(state: st, progress: zust.progress, onTap: _toggle),
            ),
            const SizedBox(height: 24),
            AnimatedSwitcher(
              duration: t.normal,
              child: Text(
                t.t(status),
                key: ValueKey(status),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: t.headingFont,
                  fontSize: 22,
                  fontWeight: t.headingWeight,
                  color: st == 2 ? (t.mono ? t.onSurface : t.primary) : t.onSurface,
                ),
              ),
            ),
            const SizedBox(height: 6),
            ZFocus(
              onTap: () => showLogs(context),
              radius: 8,
              child: GestureDetector(
                onTap: () => showLogs(context),
                child: Text(
                  hint,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: t.onSurfaceVariant),
                ),
              ),
            ),
            if (prefs.traffic && st != 0) ...[
              const SizedBox(height: 10),
              Text(
                '↓ ${_size(zust.rx)}   ↑ ${_size(zust.tx)}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: t.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
            const SizedBox(height: 20),
            const SectionTitle('Режим'),
            _VpnCard(
              selected: prefs.vpn,
              engine: prefs.engineName,
              onTap: () => st == 0 ? prefs.setVpn(true) : _busy(context),
            ),
            const SizedBox(height: 4),
            _ProxyLink(selected: !prefs.vpn, onTap: () => st == 0 ? prefs.setVpn(false) : _busy(context)),
            if (zust.noVpn && prefs.vpn) ...[
              const SizedBox(height: 12),
              ZCard(
                child: Row(
                  children: [
                    Icon(Icons.tv_off_rounded, color: t.primary),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Это устройство не разрешает приложениям включать VPN. Включите режим Прокси и укажите 127.0.0.1:9050 в нужном приложении.',
                        style: TextStyle(fontSize: 13, color: t.onSurface),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (st == 1 && !prefs.warp) ...[
              const SizedBox(height: 12),
              ZCard(
                child: Row(
                  children: [
                    Icon(Icons.hourglass_top_rounded, color: t.primary),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Подключение может занять 2–3 минуты, особенно в первый раз: Z.UST ищет рабочие мосты. '
                        'Это нормально - можно свернуть приложение, TOR продолжит подключаться.',
                        style: TextStyle(fontSize: 13, color: t.onSurface),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (!prefs.vpn) ...[
              const SizedBox(height: 12),
              _Tile(
                icon: Icons.send_rounded,
                title: 'Добавить в Telegram',
                subtitle: 'Telegram сам предложит подключить прокси 127.0.0.1:9050. Работает, пока включён Z.UST.',
                onTap: () => zust.openLink('tg://socks?server=127.0.0.1&port=9050'),
              ),
            ],
            const SizedBox(height: 12),
            ZCard(
              padding: EdgeInsets.zero,
              child: SettingRow(
                title: 'Через TOR вместо WARP',
                hint:
                    'Если сомневаетесь, ориентируйтесь так: WARP - для стабильного и быстрого обхода блокировок, '
                    'TOR - для анонимности и более "защищённого" подключения.',
                value: !prefs.warp,
                onChanged: (v) => st == 0 ? prefs.setEngine(v ? 'tor' : 'warp') : _busy(context),
              ),
            ),
            const SizedBox(height: 12),
            _Tile(
              icon: Icons.bolt_rounded,
              title: 'Прокси для Telegram',
              subtitle: 'MTProto-прокси: Telegram работает и без TOR.',
              onTap: () => showProxies(context),
            ),
            if (prefs.vpn) ...[
              const SizedBox(height: 12),
              _Tile(
                icon: Icons.apps_rounded,
                title: 'Приложения',
                subtitle: prefs.apps.isEmpty ? 'Все приложения' : 'Выбрано: ${prefs.apps.length}',
                onTap: () => st == 0 ? showAppPicker(context) : _busy(context),
              ),
            ],
            if (dns['supported'] == true) ...[
              const SizedBox(height: 12),
              _Tile(
                icon: (dns['current'] ?? '') != '' ? Icons.dns_rounded : Icons.dns_outlined,
                title: switch (dns['current']) {
                  'comss' => 'DNS: Comss.one',
                  'malw' => 'DNS: dns.malw.link',
                  _ => 'DNS',
                },
                subtitle: (dns['current'] ?? '') != ''
                    ? 'ChatGPT, Claude, Copilot и другие открываются без TOR. Нажмите, чтобы сменить или выключить.'
                    : 'Открывает ChatGPT, Claude, Copilot и другие сервисы, недоступные из России.',
                onTap: () => _dns(context),
              ),
            ],
            if (batteryWarn) ...[
              const SizedBox(height: 12),
              _Tile(
                icon: Icons.battery_alert_rounded,
                title: 'Ограничение батареи',
                subtitle: 'Система может остановить Z.UST в фоне. Нажмите, чтобы разрешить работу без ограничений.',
                onTap: zust.openBatterySettings,
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Основной режим: крупная карточка, выбранная подсвечена.
class _VpnCard extends StatelessWidget {
  final bool selected;
  final String engine;
  final VoidCallback onTap;
  const _VpnCard({required this.selected, required this.engine, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    final fg = selected && !t.mono ? t.onPrimaryContainer : t.onSurface;
    return ZFocus(
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: t.normal,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: selected && !t.mono ? t.primaryContainer : (t.m3e ? t.surfaceHigh : t.surface),
            borderRadius: BorderRadius.circular(t.radiusM),
            border: Border.all(color: selected ? t.primary : t.outline, width: selected ? 2 : 1),
          ),
          child: Row(
            children: [
              Icon(Icons.vpn_lock_rounded, color: selected ? fg : t.primary, size: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.t('VPN'),
                      style: TextStyle(fontSize: 17, color: fg, fontWeight: t.strongWeight),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Весь телефон или выбранные приложения через $engine. Сайты и DNS работают без настройки.',
                      style: TextStyle(fontSize: 12, color: selected && !t.mono ? fg : t.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                color: selected ? fg : t.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Запасной режим: неприметная строка под карточкой VPN.
class _ProxyLink extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  const _ProxyLink({required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    final color = selected ? t.onSurface : t.onSurfaceVariant;
    return ZFocus(
      onTap: onTap,
      radius: 8,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                size: 16,
                color: selected ? t.primary : color,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Только прокси SOCKS5 без использования VPN-подключения',
                  style: TextStyle(fontSize: 12, color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  const _Tile({required this.icon, required this.title, required this.subtitle, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    return ZFocus(
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        child: ZCard(
          child: Row(
            children: [
              Icon(icon, color: t.primary),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.t(title),
                      style: TextStyle(fontSize: 15, color: t.onSurface, fontWeight: t.strongWeight),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: TextStyle(fontSize: 12, color: t.onSurfaceVariant)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: t.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

String _size(int b) {
  if (b < 1024) return '$b Б';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} КБ';
  if (b < 1024 * 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)} МБ';
  return '${(b / 1024 / 1024 / 1024).toStringAsFixed(2)} ГБ';
}
