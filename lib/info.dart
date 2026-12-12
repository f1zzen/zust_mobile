import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

/// Новости, спонсоры и сообщество - из того же гиста, что и у версии для ПК.
const _gist = 'https://gist.githubusercontent.com/f1zzen/92a5742eb95e6e1922b268e9dd586f45/raw/';

/// Сервер Z.UST: копия GitHub для тех, у кого GitHub не открывается.
const worker = 'https://api.f1zzen.lol';

class Person {
  final String name, note;
  const Person(this.name, this.note);
}

class Info extends ChangeNotifier {
  String newsTitle = '', newsBody = '';
  List<Person> sponsors = const [Person('neton4ik', '400₽'), Person('Рустам', '1063₽'), Person('Ломен', '1800₽')];
  List<Person> community = const [
    Person('neton4ik', 'Первый донат на бусти'),
    Person('Анархист', 'Первый обзор на Z.UST'),
    Person('радостева', 'Z.UST-тян'),
    Person('ks', 'Z.UST-тян'),
    Person('Исчадие', 'Z.UST-тян'),
    Person('П.Ф', 'Z.UST-тян'),
    Person('T0ko', 'Z.UST-тян'),
  ];

  String get newsId => newsTitle.isEmpty ? '' : '$newsTitle\n$newsBody';

  /// Новая версия приложения: номер (пусто - обновлений нет) и что в ней нового.
  String version = '', updateVersion = '', updateNotes = '';
  String _abi = '';

  /// APK под этот телефон из последнего релиза - через сервер Z.UST.
  String get updateUrl {
    final abi = const ['arm64-v8a', 'armeabi-v7a', 'x86_64'].contains(_abi) ? _abi : 'arm64-v8a';
    return '$worker/dl/zust_mobile/Z.UST-android-$abi.apk';
  }

  Future<String?> _fetch(String url, {String? ua}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse(url));
      if (ua != null) req.headers.set(HttpHeaders.userAgentHeader, ua);
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      return await res.transform(utf8.decoder).join();
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  /// Последний релиз с GitHub, а если он не ответил сразу - и через сервер Z.UST.
  Future<void> checkUpdate(String current, String abi) async {
    version = current;
    _abi = abi;
    final done = Completer<Map<String, dynamic>?>();
    var left = 2;
    void take(String? body) {
      left--;
      try {
        final j = jsonDecode(body ?? '') as Map<String, dynamic>;
        if (j['tag_name'] is String && !done.isCompleted) return done.complete(j);
      } catch (_) {}
      if (left == 0 && !done.isCompleted) done.complete(null);
    }

    _fetch('https://api.github.com/repos/f1zzen/zust_mobile/releases/latest', ua: 'Z.UST').then(take);
    // воркер - запасной путь, если GitHub не ответил сразу; пропускает только этот User-Agent
    Future.delayed(const Duration(seconds: 2), () {
      if (done.isCompleted) return take(null);
      _fetch('$worker/release/mobile', ua: 'Zust/1.0').then(take);
    });
    final j = await done.future;
    if (j == null) return;
    final v = (j['tag_name'] as String).replaceFirst('v', '');
    if (!newer(v, current)) return;
    updateVersion = v;
    updateNotes = releaseNotes('${j['body'] ?? ''}');
    notifyListeners();
  }

  /// 1.0.10 > 1.0.9; "+3" и "-beta" не учитываются.
  static bool newer(String a, String b) {
    List<int> parse(String v) => v.split(RegExp(r'[-+]')).first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final x = parse(a), y = parse(b);
    for (var i = 0; i < 3; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d > 0;
    }
    return false;
  }

  /// Текст релиза без таблицы со ссылками на скачивание и строки про контрольные суммы.
  static String releaseNotes(String body) {
    final out = <String>[];
    var skip = false;
    for (final line in body.split('\n')) {
      if (line.startsWith('#')) skip = line.replaceFirst(RegExp(r'^#+\s*'), '').trim() == 'Скачать';
      if (skip || line.contains('SHA256SUMS') || line.trimLeft().startsWith('<')) continue;
      out.add(line);
    }
    return _plain(out.join('\n')).replaceAll(RegExp(r'\n{3,}'), '\n\n');
  }

  Future<String?> _get(String file) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse('$_gist$file'));
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      return await res.transform(utf8.decoder).join();
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  Future<void> load() async {
    final results = await Future.wait([_get('warning'), _get('community.json')]);
    final news = results[0]?.trim() ?? '';
    if (news.isNotEmpty && news != '#') {
      final i = news.indexOf('\n');
      newsTitle = (i < 0 ? news : news.substring(0, i)).replaceFirst(RegExp(r'^#+'), '').trim();
      newsBody = i < 0 ? '' : _plain(news.substring(i + 1).trim());
    }
    try {
      final j = jsonDecode(results[1] ?? '') as Map<String, dynamic>;
      List<Person> list(String k) => [
        for (final p in (j[k] as List? ?? const [])) Person('${(p as Map)['name'] ?? ''}', '${p['note'] ?? ''}'),
      ];
      if (j['sponsors'] != null) sponsors = list('sponsors');
      if (j['community'] != null) community = list('community');
    } catch (_) {}
    notifyListeners();
  }

  /// Markdown → обычный текст: без **, `, # и со ссылками "текст (адрес)".
  static String _plain(String s) => s
      .split('\n')
      .map((l) {
        l = l.replaceFirst(RegExp(r'^#+\s*'), '').replaceFirst(RegExp(r'^[-*] '), '• ');
        l = l.replaceAll('**', '').replaceAll('__', '').replaceAll('`', '');
        return l.replaceAllMapped(RegExp(r'\[([^\]]*)\]\(([^)]*)\)'), (m) => '${m[1]} (${m[2]})');
      })
      .join('\n')
      .trim();
}
