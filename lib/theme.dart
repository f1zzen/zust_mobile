// Темы, как на ПК: 0 - M3E, 1 - Тёплая, 2 - Моно, 3 - Классика, 4 - Лёгкая, 5 - Волна,
// дальше - готовые стили с ПК (v3/themes/*.json) со своей палитрой.

import 'dart:math';
import 'package:flutter/material.dart';

// новые - только в конец: номер темы хранится в настройках
enum ZStyle { m3e, warm, mono, classic, lite, wave, nightChat, emerald, luna, nineties }

const styleNames = ['M3E', 'Тёплая', 'Моно', 'Классика', 'Лёгкая', 'Волна', 'M3E++', 'Сияние', 'Луна', 'XP'];

/// Готовый стиль: формы и поведение берутся у [base], цвета и шрифт - свои.
class Preset {
  final ZStyle base;
  final bool dark;
  final Color background, surface, surfaceHigh, onSurface, onSurfaceVariant, outline;
  final Color primary, onPrimary, primaryContainer, onPrimaryContainer, success, error;
  final double radius;
  final String font;
  final bool pill, border;

  /// Цвета фона со свечением: первый - заливка, остальные - пятна.
  final List<Color> glow;

  const Preset({
    required this.base,
    required this.dark,
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.outline,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.success,
    required this.error,
    required this.radius,
    required this.font,
    required this.pill,
    required this.border,
    this.glow = const [],
  });
}

const presets = {
  ZStyle.nightChat: Preset(
    base: ZStyle.m3e,
    dark: true,
    background: Color(0xFF17212B),
    surface: Color(0xCC1E2C3A),
    surfaceHigh: Color(0xFF243446),
    onSurface: Color(0xFFF2F5F8),
    onSurfaceVariant: Color(0xFF7D8B99),
    outline: Color(0xFF2C3B4B),
    primary: Color(0xFF5EA5E8),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFF2B5278),
    onPrimaryContainer: Color(0xFFE3F0FC),
    success: Color(0xFF6FCF73),
    error: Color(0xFFFFB4AB),
    radius: 12,
    font: 'GoogleSans',
    pill: false,
    border: false,
    glow: [Color(0xFF141D26), Color(0xFF1D3550), Color(0xFF173042), Color(0xFF1B2A45)],
  ),
  ZStyle.emerald: Preset(
    base: ZStyle.m3e,
    dark: true,
    background: Color(0xFF0A0D0B),
    surface: Color(0xB8121212),
    surfaceHigh: Color(0xD01F1F1F),
    onSurface: Color(0xFFF0F0F0),
    onSurfaceVariant: Color(0xFFA3A3A3),
    outline: Color(0x26FFFFFF),
    primary: Color(0xFF3BD46A),
    onPrimary: Color(0xFF04140A),
    primaryContainer: Color(0x1FFFFFFF),
    onPrimaryContainer: Colors.white,
    success: Color(0xFF3BD46A),
    error: Color(0xFFFF6B57),
    radius: 22,
    font: 'Onest',
    pill: true,
    border: true,
    glow: [Color(0xFF050A08), Color(0xFF0D6A7A), Color(0xFF1F9A2E), Color(0xFF0B3F8F)],
  ),
  ZStyle.luna: Preset(
    base: ZStyle.warm,
    dark: false,
    background: Color(0xFFECE9D8),
    surface: Colors.white,
    surfaceHigh: Color(0xFFF4F3EE),
    onSurface: Colors.black,
    onSurfaceVariant: Color(0xFF4D4D4D),
    outline: Color(0xFF7F9DB9),
    primary: Color(0xFF245EDB),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFD6E2FB),
    onPrimaryContainer: Color(0xFF0C2F86),
    success: Color(0xFF3C9A3C),
    error: Color(0xFFC42B1C),
    radius: 3,
    font: 'Roboto',
    pill: false,
    border: true,
  ),
  ZStyle.nineties: Preset(
    base: ZStyle.lite,
    dark: false,
    background: Color(0xFF008080),
    surface: Color(0xFFC0C0C0),
    surfaceHigh: Color(0xFFD4D0C8),
    onSurface: Colors.black,
    onSurfaceVariant: Color(0xFF404040),
    outline: Color(0xFF808080),
    primary: Color(0xFF000080),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFA6CAF0),
    onPrimaryContainer: Color(0xFF000040),
    success: Color(0xFF008000),
    error: Color(0xFF800000),
    radius: 1,
    font: 'Roboto',
    pill: false,
    border: true,
  ),
};
const accents = [
  Color(0xFF8E6CEF),
  Color(0xFFC96442),
  Color(0xFF4F8CF7),
  Color(0xFF2FB38C),
  Color(0xFFE8833A),
  Color(0xFFE05584),
  Color(0xFF9AA0A6),
];

/// Смесь как `a.mix(b, f)` в Slint: f - доля цвета [a].
Color mix(Color a, Color b, double f) => Color.lerp(b, a, f)!;

Color brighter(Color c, double f) {
  final h = HSVColor.fromColor(c);
  return h
      .withValue((h.value * (1 + f)).clamp(0, 1))
      .withSaturation((h.saturation * (1 - f * 0.35)).clamp(0, 1))
      .toColor();
}

Color darker(Color c, double f) {
  final h = HSVColor.fromColor(c);
  return h.withValue((h.value / (1 + f)).clamp(0, 1)).toColor();
}

class ZTheme {
  final ZStyle style;
  final bool darkPref;
  final bool animations;
  final Color accent;

  /// Палитра тёмной M3E: 0 - нейтральная, 1 - яркая, 2 - чёрная.
  final int tone;

  const ZTheme({
    this.style = ZStyle.classic,
    this.darkPref = true,
    this.animations = true,
    this.accent = const Color(0xFF8E6CEF),
    this.tone = 0,
  });

  ZTheme copyWith({ZStyle? style, bool? dark, bool? animations, Color? accent, int? tone}) => ZTheme(
    style: style ?? this.style,
    darkPref: dark ?? darkPref,
    animations: animations ?? this.animations,
    accent: accent ?? this.accent,
    tone: tone ?? this.tone,
  );

  /// Выбор палитры есть только у тёмной M3E со своим цветом.
  bool get hasTones => m3e && !wave && preset == null && dark;

  Preset? get preset => style == ZStyle.emerald ? _glow : presets[style];

  /// "Сияние" (бывший Изумруд): тёмный фон и переливы выбранного цвета.
  Preset get _glow {
    // зелёный из списка цветов - ровно прежний Изумруд
    if (accent.toARGB32() == accents[3].toARGB32()) return presets[ZStyle.emerald]!;
    final h = HSVColor.fromColor(accent);
    final sat = h.saturation.clamp(.55, .8);
    Color at(double shift, double s, double v) => HSVColor.fromAHSV(1, (h.hue + shift) % 360, s, v).toColor();
    // тёмные оттенки (синий, фиолетовый) тонут в пятнах фона: светлеем до яркости зелёного Изумруда
    var ps = sat;
    var primary = at(0, ps, 1);
    while (primary.computeLuminance() < .3 && ps > .2) {
      ps -= .05;
      primary = at(0, ps, 1);
    }
    final base = presets[ZStyle.emerald]!;
    return Preset(
      base: base.base,
      dark: true,
      background: mix(accent, const Color(0xFF0A0A0B), .03),
      surface: base.surface,
      surfaceHigh: base.surfaceHigh,
      onSurface: base.onSurface,
      onSurfaceVariant: base.onSurfaceVariant,
      outline: base.outline,
      primary: primary,
      onPrimary: darker(primary, 5),
      primaryContainer: base.primaryContainer,
      onPrimaryContainer: base.onPrimaryContainer,
      success: base.success,
      error: base.error,
      radius: base.radius,
      font: base.font,
      pill: base.pill,
      border: base.border,
      // пятна сдвинуты по оттенку, как у Изумруда: бирюза, зелень и синева вокруг зелёного
      glow: [mix(accent, const Color(0xFF050505), .05), at(50, .85, .48), at(-10, .8, .6), at(80, .92, .56)],
    );
  }

  /// Формы и поведение: "Волна" - как M3E, готовые стили - как свой базовый.
  ZStyle get base => wave ? ZStyle.m3e : preset?.base ?? style;
  bool get m3e => base == ZStyle.m3e;
  bool get warm => base == ZStyle.warm;
  bool get mono => base == ZStyle.mono;
  bool get classic => base == ZStyle.classic;
  bool get lite => base == ZStyle.lite;
  bool get wave => style == ZStyle.wave;
  bool get motion => animations && !lite;

  /// Тема со своими цветами, где светлую/тёмную и цвет не выбрать.
  bool get fixedColors => mono || classic || (preset != null && style != ZStyle.emerald);
  bool get dark => preset?.dark ?? (darkPref || classic || wave);

  /// Цвета фона со свечением; пусто - фон обычный.
  List<Color> get glow {
    if (!wave) return preset?.glow ?? const [];
    final h = HSVColor.fromColor(accent);
    final sat = max(.6, h.saturation);
    Color at(double shift, double v) => HSVColor.fromAHSV(1, (h.hue + shift) % 360, sat, v).toColor();
    return [Colors.black, at(0, .95), at(60, .9), at(180, .85), at(290, .9)];
  }

  /// Фон выезжающих снизу окон: всегда непрозрачный.
  Color get sheet => classic
      ? const Color(0xFF0E0718)
      : wave
      ? const Color(0xFF0E0E10)
      : surface.withValues(alpha: 1);

  Duration get fast => Duration(milliseconds: motion ? 150 : 0);
  Duration get normal => Duration(milliseconds: motion ? 320 : 0);
  Duration get slow => Duration(milliseconds: motion ? 600 : 0);

  Color? _tone(String role) {
    if (!hasTones) return null;
    final h = HSVColor.fromColor(accent);
    final vivid = HSVColor.fromAHSV(1, h.hue, max(.55, h.saturation), 1).toColor();
    final (bg, surface, high) = switch (tone) {
      0 => (
        mix(accent, const Color(0xFF0F0F11), .02),
        mix(accent, const Color(0xFF1A1A1D), .03),
        mix(accent, const Color(0xFF26262A), .04),
      ),
      2 => (Colors.black, const Color(0xFF121214), const Color(0xFF1D1D20)),
      _ => (
        mix(accent, const Color(0xFF07050B), .12),
        mix(accent, const Color(0xFF151020), .18),
        mix(accent, const Color(0xFF231B33), .26),
      ),
    };
    return switch (role) {
      'bg' => bg,
      'surface' => surface,
      'high' => high,
      'primary' => vivid,
      'onPrimary' => Colors.white,
      'container' => tone == 1 ? darker(vivid, .9) : mix(vivid, surface, .5),
      'onContainer' => Colors.white,
      _ => null,
    };
  }

  // ---------- цвета ----------
  Color get background =>
      _tone('bg') ??
      preset?.background ??
      (wave
          ? Colors.black
          : warm
          ? (dark ? mix(accent, const Color(0xFF262421), .06) : mix(accent, const Color(0xFFF3EFE6), .07))
          : mono
          ? (dark ? Colors.black : Colors.white)
          : classic
          ? const Color(0xFF05010A)
          : m3e
          ? (dark ? mix(accent, const Color(0xFF07050B), .12) : mix(accent, const Color(0xFFFDFBFF), .04))
          : dark
          ? mix(accent, const Color(0xFF100F14), .07)
          : mix(accent, const Color(0xFFFDFBFF), .05));

  Color get surface =>
      _tone('surface') ??
      preset?.surface ??
      (wave
          ? Colors.white.withValues(alpha: .07)
          : warm
          ? (dark ? mix(accent, const Color(0xFF2E2B27), .07) : mix(accent, const Color(0xFFFAF8F3), .04))
          : mono
          ? (dark ? const Color(0xFF121212) : const Color(0xFFF3F3F3))
          : classic
          ? Colors.white.withValues(alpha: .06)
          : m3e
          ? (dark ? mix(accent, const Color(0xFF151020), .18) : mix(accent, const Color(0xFFF4EEFC), .10))
          : dark
          ? mix(accent, const Color(0xFF1B1921), .10)
          : mix(accent, const Color(0xFFF3EFF9), .10));

  Color get surfaceHigh =>
      _tone('high') ??
      preset?.surfaceHigh ??
      (wave
          ? Colors.white.withValues(alpha: .12)
          : warm
          ? (dark ? mix(accent, const Color(0xFF3A3631), .10) : mix(accent, const Color(0xFFE9E3D6), .12))
          : mono
          ? (dark ? const Color(0xFF1F1F1F) : const Color(0xFFE7E7E7))
          : classic
          ? Colors.white.withValues(alpha: .12)
          : m3e
          ? (dark ? mix(accent, const Color(0xFF231B33), .26) : mix(accent, const Color(0xFFEBE3F7), .18))
          : dark
          ? mix(accent, const Color(0xFF2A2632), .16)
          : mix(accent, const Color(0xFFE8E1F1), .16));

  Color get onSurface =>
      preset?.onSurface ??
      (warm
          ? (dark ? mix(accent, const Color(0xFFECE6DC), .05) : mix(accent, const Color(0xFF2A2520), .08))
          : mono
          ? (dark ? Colors.white : Colors.black)
          : dark
          ? const Color(0xFFEBE6F0)
          : const Color(0xFF1C1A21));

  Color get onSurfaceVariant =>
      preset?.onSurfaceVariant ??
      (warm
          ? (dark ? mix(accent, const Color(0xFFAEA596), .10) : mix(accent, const Color(0xFF6E655B), .10))
          : mono
          ? (dark ? const Color(0xFF8C8C8C) : const Color(0xFF6B6B6B))
          : dark
          ? const Color(0xFFB8B1C4)
          : const Color(0xFF57525F));

  Color get outline =>
      preset?.outline ??
      (wave
          ? Colors.white.withValues(alpha: .12)
          : warm
          ? onSurface.withValues(alpha: .14)
          : dark
          ? Colors.white.withValues(alpha: .13)
          : Colors.black.withValues(alpha: .13));

  Color get primary =>
      _tone('primary') ??
      preset?.primary ??
      (wave
          ? brighter(accent, .45)
          : mono
          ? onSurface
          : m3e
          ? (dark ? mix(accent, Colors.white, .72) : darker(accent, .18))
          : dark
          ? brighter(accent, .28)
          : darker(accent, .12));

  Color get onPrimary =>
      _tone('onPrimary') ??
      preset?.onPrimary ??
      (wave
          ? Colors.black
          : mono
          ? background
          : warm || !dark
          ? Colors.white
          : darker(accent, .70));

  Color get primaryContainer =>
      _tone('container') ??
      preset?.primaryContainer ??
      (wave
          ? Colors.white.withValues(alpha: .14)
          : mono
          ? surfaceHigh
          : warm
          ? mix(accent, background, .20)
          : m3e
          ? (dark ? mix(accent, const Color(0xFF1C1233), .58) : mix(accent, Colors.white, .40))
          : dark
          ? mix(accent, const Color(0xFF2A2433), .38)
          : mix(accent, Colors.white, .24));

  Color get onPrimaryContainer =>
      _tone('onContainer') ??
      preset?.onPrimaryContainer ??
      (wave
          ? Colors.white
          : mono
          ? onSurface
          : dark
          ? mix(accent, Colors.white, .22)
          : darker(accent, .55));

  Color get success =>
      preset?.success ??
      (mono
          ? accent
          : dark
          ? const Color(0xFF86DBA0)
          : const Color(0xFF1E7A3C));
  Color get error => preset?.error ?? _error;
  Color get _error => dark ? const Color(0xFFFFB4AB) : const Color(0xFFBA1A1A);

  // ---------- формы ----------
  double get radiusS => preset != null ? preset!.radius * .65 : _radiusS;
  double get radiusM => preset?.radius ?? _radiusM;
  double get radiusL => preset != null ? preset!.radius * 1.45 : _radiusL;
  double get _radiusS => lite
      ? 4
      : warm
      ? 8
      : mono
      ? 10
      : classic
      ? 8
      : 14;
  double get _radiusM => lite
      ? 6
      : warm
      ? 12
      : mono
      ? 14
      : classic
      ? 12
      : 22;
  double get _radiusL => lite
      ? 8
      : warm
      ? 16
      : mono
      ? 18
      : classic
      ? 18
      : 32;
  bool get pillButtons => preset?.pill ?? (m3e || classic);
  bool get cardBorder => preset?.border ?? (warm || classic || wave);

  // ---------- шрифты ----------
  String get font => preset?.font ?? (wave ? 'Onest' : _font);
  String get _font => mono
      ? 'IBMPlexMono'
      : classic || lite
      ? 'Onest'
      : 'GoogleSans';
  String get headingFont => warm && preset == null ? 'Lora' : font;
  FontWeight get headingWeight => warm
      ? FontWeight.w500
      : (mono || m3e)
      ? FontWeight.w600
      : FontWeight.w700;
  FontWeight get strongWeight => m3e ? FontWeight.w500 : FontWeight.w600;
  double get displaySize => m3e
      ? 40
      : warm
      ? 34
      : mono
      ? 26
      : 30;
  bool get leftAligned => warm || mono;

  /// Текст в "Моно" - строчными, как в версии для ПК.
  String t(String s) => mono ? s.toLowerCase() : s;

  ThemeData get material => ThemeData(
    useMaterial3: true,
    brightness: dark ? Brightness.dark : Brightness.light,
    scaffoldBackgroundColor: background,
    fontFamily: font,
    colorScheme: ColorScheme.fromSeed(
      seedColor: accent,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: primary,
      onPrimary: onPrimary,
      surface: background,
      onSurface: onSurface,
    ),
    splashFactory: lite ? NoSplash.splashFactory : InkSparkle.splashFactory,
  );
}

/// Доступ к текущей теме из любого виджета: `ZThemeScope.of(context)`.
class ZThemeScope extends InheritedWidget {
  final ZTheme theme;
  const ZThemeScope({super.key, required this.theme, required super.child});

  static ZTheme of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ZThemeScope>()?.theme ?? const ZTheme();

  @override
  bool updateShouldNotify(ZThemeScope old) => old.theme != theme;
}
