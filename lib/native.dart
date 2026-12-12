// Связь с ZustService (Kotlin): TOR и VPN живут в сервисе, интерфейс только показывает состояние.

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum TorState { off, connecting, on }

class AppInfo {
  final String name;
  final String package;
  final Uint8List icon;
  AppInfo(this.name, this.package, this.icon);
}

class Zust extends ChangeNotifier {
  static const _method = MethodChannel('com.f1zzen.zust/native');
  static const _events = EventChannel('com.f1zzen.zust/events');

  TorState state = TorState.off;
  int progress = 0;

  /// Трафик TOR с момента включения, байты.
  int rx = 0, tx = 0;
  String lastLog = '';
  final List<String> logs = [];
  StreamSubscription? _sub;

  /// WARP не подключился и TOR может помочь (сервис уже остановлен).
  final _warpFailed = StreamController<void>.broadcast();
  Stream<void> get warpFailed => _warpFailed.stream;

  /// Нажали "включить", но сервис ещё не ответил (или ждём согласия на VPN).
  bool pending = false;

  /// На устройстве нет окна согласия на VPN (бывает на телевизорах): работает только прокси.
  bool noVpn = false;

  Future<void> init() async {
    try {
      final old = await _method.invokeListMethod<String>('logs');
      if (old != null) logs.addAll(old);
    } catch (_) {}
    _sub = _events.receiveBroadcastStream().listen((e) {
      final m = Map<String, dynamic>.from(e as Map);
      state = TorState.values[(m['state'] as int).clamp(0, 2)];
      progress = m['progress'] as int;
      rx = (m['rx'] as int?) ?? 0;
      tx = (m['tx'] as int?) ?? 0;
      final line = m['line'] as String?;
      if (line != null) {
        logs.add(m['entry'] as String? ?? line);
        if (logs.length > 400) logs.removeRange(0, logs.length - 400);
        lastLog = line;
        if (line == 'VPN не разрешён') pending = false;
      } else if ((m['log'] as String?)?.isNotEmpty ?? false) {
        lastLog = m['log'] as String;
      }
      if (state != TorState.off) pending = false;
      notifyListeners();
      if (m['warp_failed'] == true) _warpFailed.add(null);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _warpFailed.close();
    super.dispose();
  }

  Future<void> start({required bool vpn, required String engine, required List<String> apps}) async {
    pending = true;
    notifyListeners();
    final r = await _method.invokeMethod<String>('start', {
      'mode': vpn ? 'vpn' : 'proxy',
      'engine': engine,
      'apps': apps,
    });
    if (r == 'novpn') {
      pending = false;
      noVpn = true;
      notifyListeners();
      return;
    }
    // ждём окно согласия на VPN дольше; если сервис так и не ответил - снимаем "ожидание"
    Future.delayed(Duration(seconds: r == 'consent' ? 60 : 10), () {
      if (pending && state == TorState.off) {
        pending = false;
        notifyListeners();
      }
    });
  }

  Future<void> stop() async {
    pending = false;
    await _method.invokeMethod('stop');
  }

  Future<List<AppInfo>> apps() async {
    final list = await _method.invokeListMethod<Map>('apps') ?? [];
    return list.map((m) => AppInfo(m['name'] as String, m['package'] as String, m['icon'] as Uint8List)).toList();
  }

  Future<bool> isTv() async {
    try {
      return await _method.invokeMethod<bool>('isTv') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Режим для кнопки в шторке.
  Future<void> saveMode(bool vpn, List<String> apps, String engine) async {
    try {
      await _method.invokeMethod('saveMode', {'mode': vpn ? 'vpn' : 'proxy', 'apps': apps, 'engine': engine});
    } catch (_) {}
  }

  /// "asked" - система спросила сама, "manual" - нужно добавить вручную.
  Future<String> addTile() async {
    try {
      return await _method.invokeMethod<String>('addTile') ?? 'manual';
    } catch (_) {
      return 'manual';
    }
  }

  /// Готовый DNS: {supported, current: "comss" / "malw" / "", direct}.
  Future<Map<String, Object>> dnsStatus() async {
    try {
      final m = await _method.invokeMapMethod<String, Object>('dnsStatus');
      return m ?? const {};
    } catch (_) {
      return const {};
    }
  }

  /// id - включить этот DNS, "" - вернуть прежний.
  /// "on" / "off" - переключил сам Z.UST, "manual" - открыты настройки.
  Future<String> dnsSet(String id) async {
    try {
      return await _method.invokeMethod<String>('dnsSet', {'id': id}) ?? 'manual';
    } catch (_) {
      return 'manual';
    }
  }

  Future<bool> batteryOptimized() async => await _method.invokeMethod<bool>('batteryOptimized') ?? false;
  Future<void> openBatterySettings() => _method.invokeMethod('openBatterySettings');
  Future<void> forgetBridges() => _method.invokeMethod('forgetBridges');
  Future<void> openLink(String url) => _method.invokeMethod('openLink', {'url': url});

  /// Версия приложения и основная архитектура процессора (arm64-v8a и т.п.).
  Future<void> share(String text) => _method.invokeMethod('share', {'text': text});

  Future<(String, String)> appInfo() async {
    final m = await _method.invokeMapMethod<String, String>('appInfo') ?? {};
    return (m['version'] ?? '', m['abi'] ?? '');
  }

  /// Прокси для Telegram с mtproxy.bar.
  Future<List<TgProxy>> proxies() async {
    final list = await _method.invokeListMethod<Map>('proxies') ?? [];
    return list
        .map((m) => TgProxy(m['host'] as String, m['port'] as String, m['secret'] as String, m['country'] as String))
        .toList();
  }
}

class TgProxy {
  final String host, port, secret, country;
  TgProxy(this.host, this.port, this.secret, this.country);

  String get link =>
      Uri(scheme: 'tg', host: 'proxy', queryParameters: {'server': host, 'port': port, 'secret': secret}).toString();
}
