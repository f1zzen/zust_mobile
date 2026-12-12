<br />
<div align="center">
  <img src="images/zust_icon.png" alt="Z.UST" width="140" height="140">
  <h1 align="center">Z.UST для Android</h1>
  <p align="center">
    WARP и TOR в одну кнопку.
    <br />
    <a href="https://t.me/zdotust"><strong>Канал проекта</strong></a>
    &middot;
    <a href="https://github.com/f1zzen/zust">Z.UST для ПК</a>
  </p>
</div>

## Что это

Z.UST подключает телефон к **WARP** или к **TOR** - там, где обычный VPN не работает.

### WARP

WARP - бесплатный VPN от [Cloudflare](https://one.one.one.one/). Обычный WireGuard в РФ режут по первому пакету,
поэтому Z.UST ходит к WARP через [mihomo](https://github.com/MetaCubeX/mihomo) с маскировкой:

- **AmneziaWG** - WireGuard с мусорными пакетами перед рукопожатием и первым пакетом под видом QUIC (HTTP/3).
  Четыре выхода на разные адреса и порты WARP (2408, 8886, 4500, 1701): провайдеры режут разные.
- **MASQUE** - протокол WARP поверх HTTP/3, и запасной вариант поверх HTTP/2, если QUIC режут целиком.

Перед "Подключено" Z.UST проверяет все выходы и встаёт на первый живой. При смене сети (Wi-Fi <=> мобильный)
или нестабильном соединении WARP переподключается сам.

Устройство WARP регистрируется один раз: ключи создаются на телефоне и никуда не уходят. Запрос идёт напрямую
в Cloudflare, а если провайдер не пускает - через сервер Z.UST (`api.f1zzen.lol`).

Важно: WARP - это не анонимность. Сайты видят IP Cloudflare в вашей стране, поэтому сайты, закрытые для РФ
со своей стороны, через WARP не откроются - для них TOR.

### TOR

Переключатель "Через TOR вместо WARP". Z.UST подключается к TOR через мосты, поэтому он работает и там, где сам
TOR заблокирован. Мосты Z.UST находит сам: берёт сохранённые, потом свежие от сервера Z.UST и с torproject.org,
а после подключения скачивает новые уже через TOR и запоминает рабочие.

### Режимы

- **VPN** (по умолчанию) - через WARP или TOR идёт трафик всего телефона или только выбранных приложений.
- **Только прокси SOCKS5** - `127.0.0.1:9050`. Его можно указать в Telegram (кнопка
  "Добавить в Telegram") или в браузере, остальной телефон работает напрямую.

Z.UST живёт в фоновом сервисе с уведомлением и не отключается, когда приложение закрыто.
Пять тем оформления - те же, что в Z.UST для ПК.

## Установка

1. Скачайте APK из [релизов](../../releases). Выбирайте `app-arm64-v8a-release.apk`,
   а для старых (32-битных) телефонов - `app-armeabi-v7a-release.apk`. Если не знаете какой у вас телефон то берите первую.
2. Откройте файл и разрешите установку из этого источника.
3. Play Protect может предупредить, что разработчик неизвестен: "Подробнее" → "Всё равно установить".

**Нужен Android 7.0 или новее!**

## Первый запуск

- Приложение попросит разрешение на уведомления, а в режиме VPN, соответственно,  подключение VPN.
- WARP подключается за несколько секунд. Первое подключение TOR может занять 2-3 минуты: Z.UST ищет рабочие мосты. Дальше быстрее :D
- Если телефон агрессивно экономит батарею (Xiaomi, Huawei, Samsung), отключите для Z.UST
  оптимизацию батареи - внизу будет кнопка.
- В режиме VPN через TOR браузеры могут показывать капчу - это норма. Так они реагируют на TOR

## Сборка

Нужны Flutter 3.47+ и Android SDK с NDK.

```
flutter build apk --release --split-per-abi
```

Для подписи релиза положите `android/key.properties` (`storeFile`, `storePassword`,
`keyAlias`, `keyPassword`). Без него APK подписывается отладочным ключом!

## Внутри?

- [tor](https://www.torproject.org/) 0.4.9.6 и [lyrebird](https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird) (obfs4, webtunnel)
- [mihomo](https://github.com/MetaCubeX/mihomo) 1.19.34 - WARP (AmneziaWG и MASQUE), собран урезанным из исходников
- [hev-socks5-tunnel](https://github.com/heiher/hev-socks5-tunnel) - VPN поверх SOCKS, DNS через WARP или TOR

## Лицензия

[GPL-3.0](LICENSE) - как у mihomo, который лежит внутри.

## Благодарности

- [MetaCubeX](https://github.com/MetaCubeX) за [mihomo](https://github.com/MetaCubeX/mihomo)
- [Amnezia](https://github.com/amnezia-vpn) за [AmneziaWG](https://github.com/amnezia-vpn/amneziawg-go)
- [Cloudflare](https://one.one.one.one/) за WARP
- [Tor Project](https://www.torproject.org/) за TOR и мосты
- [heiher](https://github.com/heiher) за [hev-socks5-tunnel](https://github.com/heiher/hev-socks5-tunnel)
