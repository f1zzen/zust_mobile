import 'package:flutter/material.dart';
import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets/ui.dart';

/// Прокси для Telegram (MTProto) - работают без TOR. Список с mtproxy.bar, как на ПК.
void showProxies(BuildContext context) {
  final t = ZThemeScope.of(context);
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: t.sheet,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(t.radiusL))),
    builder: (_) => ZThemeScope(
      theme: t,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: .75,
        maxChildSize: .95,
        builder: (context, scroll) => _ProxyList(scroll: scroll),
      ),
    ),
  );
}

class _ProxyList extends StatefulWidget {
  final ScrollController scroll;
  const _ProxyList({required this.scroll});

  @override
  State<_ProxyList> createState() => _ProxyListState();
}

class _ProxyListState extends State<_ProxyList> {
  List<TgProxy> list = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      list = await zust.proxies();
      error = null;
    } catch (_) {
      error = 'Список прокси не загрузился. Проверьте интернет и попробуйте ещё раз.';
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              t.t('Прокси для Telegram'),
              style: TextStyle(
                fontFamily: t.headingFont,
                fontSize: 20,
                fontWeight: t.headingWeight,
                color: t.onSurface,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(
            'Работают без TOR - нажмите, чтобы добавить в Telegram. Список: mtproxy.bar',
            style: TextStyle(fontSize: 12, color: t.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: loading
              ? Center(child: CircularProgressIndicator(color: t.primary))
              : error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: t.onSurfaceVariant),
                    ),
                  ),
                )
              : ListView.builder(
                  controller: widget.scroll,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                  itemCount: list.length,
                  itemBuilder: (_, i) => _Row(proxy: list[i]),
                ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  final TgProxy proxy;
  const _Row({required this.proxy});

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    void open() => zust.openLink(proxy.link);
    return ZFocus(
      onTap: open,
      child: InkWell(
        onTap: open,
        borderRadius: BorderRadius.circular(t.radiusM),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 34,
                child: Text(proxy.country, style: TextStyle(fontSize: 13, color: t.onSurfaceVariant)),
              ),
              Expanded(
                child: Text(
                  '${proxy.host}:${proxy.port}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: t.onSurface),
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
