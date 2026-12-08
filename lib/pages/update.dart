import 'package:flutter/material.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/ui.dart';

/// "Что нового": вышла новая версия, кнопка скачивает APK под этот телефон.
Future<void> showUpdate(BuildContext context) {
  final t = ZThemeScope.of(context);
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: t.sheet,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(t.radiusL))),
    builder: (_) => ZThemeScope(theme: t, child: const _Update()),
  );
}

class _Update extends StatelessWidget {
  const _Update();

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .7,
      maxChildSize: .95,
      builder: (context, scroll) => Column(
        children: [
          Expanded(
            child: ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
              children: [
                Text(
                  t.t('Что нового в v${info.updateVersion}'),
                  style: TextStyle(
                    fontFamily: t.headingFont,
                    fontSize: 22,
                    fontWeight: t.headingWeight,
                    color: t.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text('Вышла новая версия Z.UST.', style: TextStyle(fontSize: 13, color: t.onSurfaceVariant)),
                const SizedBox(height: 16),
                Text(
                  info.updateNotes.isEmpty ? 'Описание не загрузилось.' : info.updateNotes,
                  style: TextStyle(fontSize: 14, height: 1.4, color: t.onSurface),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: ZButton('Позже', kind: BtnKind.outline, expand: true, onTap: () => Navigator.pop(context)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ZButton(
                      'Скачать',
                      icon: Icons.download_rounded,
                      expand: true,
                      onTap: () {
                        zust.openLink(info.updateUrl);
                        Navigator.pop(context);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
