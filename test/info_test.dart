import 'package:flutter_test/flutter_test.dart';
import 'package:zust_mobile/info.dart';

void main() {
  test('versions', () {
    expect(Info.newer('1.0.3', '1.0.2'), isTrue);
    expect(Info.newer('1.0.10', '1.0.9'), isTrue);
    expect(Info.newer('1.0.2', '1.0.2'), isFalse);
    expect(Info.newer('1.0.1', '1.0.2'), isFalse);
  });

  test('notes drop downloads', () {
    const body =
        'Небольшое обновление.\n\n### Скачать\n\n<table>\n<tr><td>x</td></tr>\n</table>\n\nПроверить: `SHA256SUMS.txt`.\n\n### Новое\n\n- **Свой цвет.** Любой.\n';
    expect(Info.releaseNotes(body), 'Небольшое обновление.\n\nНовое\n\n• Свой цвет. Любой.');
  });
}
