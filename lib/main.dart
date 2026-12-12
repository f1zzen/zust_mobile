import 'dart:math';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'info.dart';
import 'native.dart';
import 'pages/about.dart';
import 'pages/home.dart';
import 'pages/settings.dart';
import 'pages/update.dart';
import 'theme.dart';
import 'widgets/motion.dart';
import 'widgets/ui.dart';

final zust = Zust();
final prefs = Prefs();
final info = Info();

/// Настройки интерфейса и режима, хранятся между запусками.
class Prefs extends ChangeNotifier {
  late SharedPreferences _p;
  ZTheme theme = const ZTheme();
  bool vpn = false;

  /// 'warp' или 'tor' - один для обоих режимов.
  String engine = 'warp';
  List<String> apps = [];
  bool traffic = false;
  bool autoVpn = false;
  bool tv = false;

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    theme = ZTheme(
      style: ZStyle.values[(_p.getInt('style') ?? ZStyle.classic.index).clamp(0, ZStyle.values.length - 1)],
      darkPref: _p.getBool('dark') ?? true,
      animations: _p.getBool('animations') ?? true,
      accent: Color(_p.getInt('accent') ?? 0xFF8E6CEF),
      tone: (_p.getInt('m3e_tone') ?? 0).clamp(0, 2),
    );
    // по умолчанию VPN: с WARP весь телефон работает без настройки приложений
    vpn = _p.getBool('vpn') ?? true;
    engine = _p.getString('engine') ?? 'warp';
    apps = _p.getStringList('apps') ?? [];
    traffic = _p.getBool('traffic') ?? false;
    autoVpn = _p.getBool('auto_vpn') ?? false;
    // кнопка в шторке берёт режим отсюда, даже если Z.UST ещё ни разу не включали
    _saveMode();
  }

  void setAutoVpn(bool v) {
    autoVpn = v;
    _p.setBool('auto_vpn', v);
    notifyListeners();
  }

  void setTraffic(bool v) {
    traffic = v;
    _p.setBool('traffic', v);
    notifyListeners();
  }

  void setTheme(ZTheme t) {
    theme = t;
    // пока тему не меняли, не запоминаем: иначе застынет текущая тема по умолчанию
    if (_p.containsKey('style') || t.style != ZStyle.classic) _p.setInt('style', t.style.index);
    _p.setBool('dark', t.darkPref);
    _p.setBool('animations', t.animations);
    _p.setInt('accent', t.accent.toARGB32());
    _p.setInt('m3e_tone', t.tone);
    notifyListeners();
  }

  String get newsSeen => _p.getString('news_seen') ?? '';
  void setNewsSeen(String id) => _p.setString('news_seen', id);

  String get updateSeen => _p.getString('update_seen') ?? '';
  void setUpdateSeen(String v) => _p.setString('update_seen', v);

  bool get warp => engine == 'warp';
  String get engineName => warp ? 'WARP' : 'TOR';

  void _saveMode() => zust.saveMode(vpn, apps, engine);

  void setVpn(bool v) {
    vpn = v;
    _p.setBool('vpn', v);
    _saveMode();
    notifyListeners();
  }

  void setEngine(String e) {
    engine = e;
    _p.setString('engine', e);
    _saveMode();
    notifyListeners();
  }

  void setApps(List<String> a) {
    apps = a;
    _p.setStringList('apps', a);
    _saveMode();
    notifyListeners();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await prefs.load();
  await zust.init();
  // телевизор: пульт не всегда переключает Flutter в режим клавиатуры, рамку фокуса показываем всегда
  prefs.tv = await zust.isTv();
  if (prefs.tv) FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  runApp(const ZustApp());
}

class ZustApp extends StatelessWidget {
  const ZustApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final t = prefs.theme;
        SystemChrome.setSystemUIOverlayStyle(
          SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            statusBarIconBrightness: t.dark ? Brightness.light : Brightness.dark,
            systemNavigationBarIconBrightness: t.dark ? Brightness.light : Brightness.dark,
          ),
        );
        return MaterialApp(
          title: 'Z.UST',
          debugShowCheckedModeBanner: false,
          theme: t.material,
          builder: (context, child) => ZThemeScope(theme: t, child: child!),
          home: const Shell(),
        );
      },
    );
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int page = 0;
  StreamSubscription? _warpFailed;

  @override
  void initState() {
    super.initState();
    if (prefs.autoVpn && zust.state == TorState.off) {
      zust.start(vpn: prefs.vpn, engine: prefs.engine, apps: prefs.apps);
    }
    _startup();
    _warpFailed = zust.warpFailed.listen((_) => _offerTor());
  }

  @override
  void dispose() {
    _warpFailed?.cancel();
    super.dispose();
  }

  Future<void> _offerTor() async {
    final t = ZThemeScope.of(context);
    final ok = await showZDialog<bool>(
      context,
      (_) => AlertDialog(
        backgroundColor: t.surface,
        title: Text('WARP не подключился', style: TextStyle(color: t.onSurface)),
        content: Text(
          'Похоже, в этой сети не работает WARP. Попробуем TOR?',
          style: TextStyle(color: t.onSurface, height: 1.4),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Закрыть')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Попробовать TOR')),
        ],
      ),
    );
    if (ok != true || zust.state != TorState.off) return;
    prefs.setEngine('tor');
    zust.start(vpn: prefs.vpn, engine: prefs.engine, apps: prefs.apps);
  }

  /// Новость и "Что нового" показываются по одному разу, по очереди.
  Future<void> _startup() async {
    var (version, abi) = ('', '');
    try {
      (version, abi) = await zust.appInfo();
    } catch (_) {}
    await Future.wait([info.load(), if (version.isNotEmpty) info.checkUpdate(version, abi)]);
    if (!mounted) return;
    if (info.newsId.isNotEmpty && info.newsId != prefs.newsSeen) await showAbout(context, 0);
    if (!mounted || info.updateVersion.isEmpty || info.updateVersion == prefs.updateSeen) return;
    prefs.setUpdateSeen(info.updateVersion);
    await showUpdate(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    return Scaffold(
      backgroundColor: t.background,
      extendBody: true,
      body: Stack(
        children: [
          if (t.classic) Positioned.fill(child: StarsBackground(animate: t.motion)),
          if (t.glow.isNotEmpty)
            Positioned.fill(
              child: ListenableBuilder(
                listenable: zust,
                builder: (_, _) => GlowBackground(
                  colors: t.glow,
                  animate: t.motion && t.wave,
                  // в "Волне" пятна ярче, когда обход работает
                  lit: !t.wave ? .8 : const [.55, .8, 1.0][zust.state.index],
                  dim: t.wave ? .5 : 0,
                ),
              ),
            ),
          SafeArea(
            bottom: false,
            // телевизор и планшет: колонка по центру, а не на всю ширину
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: AnimatedSwitcher(
                  duration: t.normal,
                  switchInCurve: Curves.easeOutCubic,
                  // уходящая страница исчезает сразу - без наложения двух страниц друг на друга
                  layoutBuilder: (current, previous) => current ?? const SizedBox(),
                  transitionBuilder: (child, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween(begin: const Offset(0, .03), end: Offset.zero).animate(a),
                      child: child,
                    ),
                  ),
                  child: KeyedSubtree(key: ValueKey(page), child: page == 0 ? const HomePage() : const SettingsPage()),
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _NavBar(page: page, onTap: (i) => setState(() => page = i)),
    );
  }
}

class _NavBar extends StatelessWidget {
  final int page;
  final ValueChanged<int> onTap;
  const _NavBar({required this.page, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    const items = [(Icons.power_settings_new_rounded, 'Главная'), (Icons.tune_rounded, 'Настройки')];
    // M3E и Классика - плавающая "таблетка", остальные - обычная панель снизу
    final floating = t.m3e || t.classic;
    final bar = t.m3e && !t.mono
        ? _FluidBar(page: page, onTap: onTap, items: items)
        : Container(
            height: 68,
            decoration: BoxDecoration(
              color: floating ? (t.classic ? const Color(0xFF140A24).withValues(alpha: .9) : t.surfaceHigh) : t.surface,
              borderRadius: floating ? BorderRadius.circular(34) : null,
              border: floating
                  ? (t.classic ? Border.all(color: Colors.white.withValues(alpha: .1)) : null)
                  : Border(top: BorderSide(color: t.outline)),
            ),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: ZFocus(
                      onTap: () => onTap(i),
                      radius: 30,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onTap(i),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedContainer(
                              duration: t.normal,
                              curve: const Cubic(.34, 1.56, .64, 1),
                              width: i == page ? 60 : 40,
                              height: 30,
                              decoration: BoxDecoration(
                                color: i == page && !t.mono ? t.primaryContainer : Colors.transparent,
                                borderRadius: BorderRadius.circular(t.mono ? 0 : 15),
                                border: i == page && t.mono
                                    ? Border(bottom: BorderSide(color: t.onSurface, width: 2))
                                    : null,
                              ),
                              child: Icon(
                                items[i].$1,
                                size: 22,
                                color: i == page ? (t.mono ? t.onSurface : t.onPrimaryContainer) : t.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              t.t(items[i].$2),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: i == page ? t.strongWeight : FontWeight.w400,
                                color: i == page ? t.onSurface : t.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
    if (!floating) {
      // фон панели продолжается под системной полоской жестов
      return Container(
        color: t.surface,
        child: SafeArea(top: false, child: bar),
      );
    }
    // под "таблеткой" - плавное затемнение, чтобы список не просвечивал рядом с ней
    final base = t.classic ? const Color(0xFF05010A) : t.background;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [base.withValues(alpha: 0), base.withValues(alpha: .92), base],
          stops: const [0, .45, 1],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(40, 24, 40, 12),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: bar),
          ),
        ),
      ),
    );
  }
}

/// M3E: "таблетка" плавно едет к выбранной вкладке, её можно тянуть пальцем.
/// Иконки окрашиваются ровно там, где их накрывает таблетка.
class _FluidBar extends StatefulWidget {
  final int page;
  final ValueChanged<int> onTap;
  final List<(IconData, String)> items;
  const _FluidBar({required this.page, required this.onTap, required this.items});

  @override
  State<_FluidBar> createState() => _FluidBarState();
}

class _FluidBarState extends State<_FluidBar> with TickerProviderStateMixin {
  late final pos = AnimationController.unbounded(vsync: this, value: widget.page.toDouble());
  // 0 - обычный размер, 1 - таблетка "надута" под пальцем; пружина даёт лёгкое покачивание
  late final grow = AnimationController.unbounded(vsync: this);
  bool dragging = false;
  double dragSpeed = 0;
  Duration? lastDrag;

  // мягкие пружины с недодемпфированием: таблетка чуть проскакивает и колышется, как капля
  static const _move = SpringDescription(mass: 1, stiffness: 260, damping: 19);
  static const _swell = SpringDescription(mass: 1, stiffness: 340, damping: 14);

  int get n => widget.items.length;
  bool get motion => ZThemeScope.of(context).motion;

  @override
  void didUpdateWidget(_FluidBar old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page && !dragging) _snap(widget.page);
  }

  @override
  void dispose() {
    pos.dispose();
    grow.dispose();
    super.dispose();
  }

  void _snap(int i, [double velocity = 0]) {
    if (!motion) {
      pos.value = i.toDouble();
      return;
    }
    pos.animateWith(SpringSimulation(_move, pos.value, i.toDouble(), velocity));
  }

  void _press(bool down) {
    if (!motion) return;
    grow.animateWith(SpringSimulation(_swell, grow.value, down ? 1 : 0, grow.velocity));
  }

  void _select(int i, [double velocity = 0]) {
    _snap(i, velocity);
    _press(false);
    if (i != widget.page) widget.onTap(i);
  }

  Widget _row(ZTheme t, bool lit) => Row(
    children: [
      for (var i = 0; i < n; i++)
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(widget.items[i].$1, size: 24, color: lit ? t.primary : t.onSurfaceVariant),
              const SizedBox(height: 3),
              Text(
                t.t(widget.items[i].$2),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: lit ? t.strongWeight : FontWeight.w400,
                  color: lit ? t.primary : t.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth / n;
        int at(Offset p) => (p.dx / w).floor().clamp(0, n - 1);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _press(true),
          onTapUp: (d) => _select(at(d.localPosition)),
          onTapCancel: () => _press(false),
          onHorizontalDragStart: (_) {
            dragging = true;
            dragSpeed = 0;
            lastDrag = null;
            pos.stop();
            _press(true);
          },
          onHorizontalDragUpdate: (d) {
            final now = d.sourceTimeStamp;
            final dt = now != null && lastDrag != null ? (now - lastDrag!).inMicroseconds / 1e6 : 0.0;
            lastDrag = now;
            final step = d.delta.dx / w;
            if (dt > 0) dragSpeed = dragSpeed * .6 + step / dt * .4;
            // за крайней вкладкой - с сопротивлением
            final over = pos.value < 0 || pos.value > n - 1;
            pos.value = (pos.value + (over ? step * .3 : step)).clamp(-.15, n - .85);
          },
          onHorizontalDragEnd: (d) {
            dragging = false;
            final v = d.velocity.pixelsPerSecond.dx / w;
            // быстрый взмах докатывает таблетку до следующей вкладки
            _select((pos.value + v * .12).round().clamp(0, n - 1), v);
          },
          child: SizedBox(
            height: 68,
            child: AnimatedBuilder(
              animation: Listenable.merge([pos, grow]),
              builder: (context, _) {
                final speed = (dragging ? dragSpeed : pos.velocity).abs();
                // на ходу таблетка вытягивается вдоль движения и чуть сплющивается
                final stretch = min(speed * .07, .3);
                final g = grow.value;
                // две вкладки - это полбара: таблетка уже вкладки, иначе уходит в край
                final width = min(w - 8, 132) * (1 + stretch) + g * 14;
                final height = 60 * (1 - stretch * .35) + g * 12;
                // за край бара вылезает только "надувание" под пальцем
                final half = width / 2, room = 4 - g * 7;
                final cx = ((pos.value + .5) * w).clamp(room + half, c.maxWidth - room - half);
                final pill = Rect.fromCenter(center: Offset(cx, 34), width: width, height: height);
                final shape = RRect.fromRectAndRadius(pill, Radius.circular(pill.height / 2));
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: t.surfaceHigh, borderRadius: BorderRadius.circular(34)),
                      ),
                    ),
                    Positioned.fromRect(
                      rect: pill,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color.alphaBlend(
                            t.onSurface.withValues(alpha: .1 + g.clamp(0.0, 1.0) * .04),
                            t.surfaceHigh,
                          ),
                          borderRadius: BorderRadius.circular(pill.height / 2),
                        ),
                      ),
                    ),
                    Positioned.fill(child: _row(t, false)),
                    Positioned.fill(
                      child: ClipRRect(clipper: _PillClip(shape), child: _row(t, true)),
                    ),
                    // пульт телевизора: вкладки выбираются фокусом
                    for (var i = 0; i < n; i++)
                      Positioned(
                        left: i * w,
                        width: w,
                        top: 0,
                        bottom: 0,
                        child: ZFocus(onTap: () => _select(i), radius: 30, child: const SizedBox.expand()),
                      ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

class _PillClip extends CustomClipper<RRect> {
  final RRect shape;
  _PillClip(this.shape);

  @override
  RRect getClip(Size size) => shape;

  @override
  bool shouldReclip(_PillClip old) => old.shape != shape;
}
