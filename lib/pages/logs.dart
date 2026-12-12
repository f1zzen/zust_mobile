import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/motion.dart';

/// Журнал - отдельным экраном: в нижнем окне прокрутка тянула само окно.
void showLogs(BuildContext context) {
  final t = ZThemeScope.of(context);
  Navigator.of(context).push(
    PageRouteBuilder(
      transitionDuration: Duration(milliseconds: t.motion ? 420 : 0),
      reverseTransitionDuration: Duration(milliseconds: t.motion ? 260 : 0),
      pageBuilder: (_, _, _) => ZThemeScope(theme: t, child: const _Logs()),
      transitionsBuilder: (_, a, _, child) => Emerge(animation: a, child: child),
    ),
  );
}

enum _Kind { plain, ok, error, noise }

const _errorWords = [
  'ошибка',
  'не подключ',
  'не удалось',
  'завершился',
  'не разрешён',
  'не прошла',
  'перегружен',
  'error',
  'fatal',
  'failed',
];
const _okWords = ['подключён', 'подключено', 'vpn включён', 'bootstrapped 100%'];

_Kind _kind(String text) {
  final l = text.toLowerCase();
  if (_errorWords.any(l.contains)) return _Kind.error;
  if (_okWords.any(l.contains)) return _Kind.ok;
  // подробности tor и mihomo - нужны только для разбора проблем
  if (l.startsWith('mihomo:') ||
      l.startsWith('managed proxy') ||
      l.startsWith('bootstrapped') ||
      l.startsWith('tor ')) {
    return _Kind.noise;
  }
  return _Kind.plain;
}

class _Entry {
  final String time;
  final String text;
  final _Kind kind;
  int count = 1;
  _Entry(this.time, this.text) : kind = _kind(text);
}

final _stamp = RegExp(r'^(\d\d:\d\d:\d\d) (.*)$', dotAll: true);

/// Подряд одинаковые строки - одной записью со счётчиком.
List<_Entry> _entries(List<String> lines, int filter) {
  final out = <_Entry>[];
  for (final line in lines) {
    final m = _stamp.firstMatch(line);
    final e = m == null ? _Entry('', line) : _Entry(m[1]!, m[2]!);
    if (filter == 1 && e.kind == _Kind.noise) continue;
    if (filter == 2 && e.kind != _Kind.error) continue;
    if (out.isNotEmpty && out.last.text == e.text) {
      out.last.count++;
      continue;
    }
    out.add(e);
  }
  return out;
}

class _Logs extends StatefulWidget {
  const _Logs();

  @override
  State<_Logs> createState() => _LogsState();
}

class _LogsState extends State<_Logs> {
  /// 0 - всё, 1 - важное, 2 - ошибки
  int filter = 0;

  Future<String> _text() async {
    var head = 'Z.UST';
    try {
      final (version, abi) = await zust.appInfo();
      head = 'Z.UST $version ($abi)';
    } catch (_) {}
    return '$head\n${zust.logs.join('\n')}';
  }

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    return Scaffold(
      backgroundColor: t.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 8, 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Назад',
                    icon: Icon(Icons.arrow_back_rounded, color: t.onSurface),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      t.t('Журнал'),
                      style: TextStyle(
                        fontFamily: t.headingFont,
                        fontSize: 22,
                        fontWeight: t.headingWeight,
                        color: t.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Скопировать',
                    icon: Icon(Icons.copy_rounded, color: t.onSurfaceVariant),
                    onPressed: () async {
                      Clipboard.setData(ClipboardData(text: await _text()));
                      if (context.mounted) zToast(context, 'Журнал скопирован');
                    },
                  ),
                  IconButton(
                    tooltip: 'Поделиться',
                    icon: Icon(Icons.share_rounded, color: t.onSurfaceVariant),
                    onPressed: () async => zust.share(await _text()),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(
                children: [
                  for (final (i, name) in const [(0, 'Всё'), (1, 'Важное'), (2, 'Ошибки')])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(name),
                        selected: filter == i,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => filter = i),
                        labelStyle: TextStyle(color: filter == i ? t.onPrimaryContainer : t.onSurfaceVariant),
                        selectedColor: t.primaryContainer,
                        backgroundColor: t.surface,
                        side: BorderSide(color: filter == i ? Colors.transparent : t.outline),
                        shape: const StadiumBorder(),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: zust,
                builder: (context, _) {
                  final list = _entries(zust.logs, filter);
                  if (list.isEmpty) {
                    return Center(
                      child: Text(
                        filter == 2 ? 'Ошибок нет' : 'Пока пусто',
                        style: TextStyle(color: t.onSurfaceVariant),
                      ),
                    );
                  }
                  // свежие строки снизу, открывается сразу на них
                  return ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: list.length,
                    itemBuilder: (_, i) => _Line(list[list.length - 1 - i]),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  final _Entry e;
  const _Line(this.e);

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    final color = switch (e.kind) {
      _Kind.error => t.error,
      _Kind.ok => t.success,
      _Kind.noise => t.onSurfaceVariant,
      _Kind.plain => t.onSurface,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 64,
            child: Text(
              e.time,
              style: TextStyle(fontFamily: 'IBMPlexMono', fontSize: 12, color: t.onSurfaceVariant, height: 1.5),
            ),
          ),
          Expanded(
            child: Text(
              e.text,
              style: TextStyle(fontSize: e.kind == _Kind.noise ? 13 : 14.5, color: color, height: 1.35),
            ),
          ),
          if (e.count > 1)
            Container(
              margin: const EdgeInsets.only(left: 8, top: 1),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: t.surfaceHigh, borderRadius: BorderRadius.circular(10)),
              child: Text('×${e.count}', style: TextStyle(fontSize: 11, color: t.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}
