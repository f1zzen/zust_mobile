// Общие элементы интерфейса. Каждый подстраивается под текущую тему (ZThemeScope).

import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme.dart';

class ZCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const ZCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    return AnimatedContainer(
      duration: t.normal,
      padding: padding,
      decoration: BoxDecoration(
        color: t.m3e ? t.surfaceHigh : t.surface,
        borderRadius: BorderRadius.circular(t.radiusM),
        border: t.cardBorder || t.mono ? Border.all(color: t.outline) : null,
      ),
      child: child,
    );
  }
}

/// Пульт (Android TV) и клавиатура: стрелки выбирают, OK/Enter нажимает, вокруг выбранного - рамка.
class ZFocus extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double? radius;
  final bool autofocus;
  const ZFocus({super.key, required this.child, required this.onTap, this.radius, this.autofocus = false});

  @override
  State<ZFocus> createState() => _ZFocusState();
}

class _ZFocusState extends State<ZFocus> {
  bool lit = false;

  static const _keys = <ShortcutActivator, Intent>{
    SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
    SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
  };

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    return FocusableActionDetector(
      enabled: widget.onTap != null,
      autofocus: widget.autofocus,
      shortcuts: _keys,
      onShowFocusHighlight: (v) => setState(() => lit = v),
      // выбранное пультом - в середину экрана, а не под нижнюю панель
      onFocusChange: (f) {
        if (f) Scrollable.ensureVisible(context, alignment: .5, duration: t.normal, curve: Curves.easeOutCubic);
      },
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap?.call();
            return null;
          },
        ),
      },
      child: Container(
        foregroundDecoration: lit
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius ?? t.radiusM),
                border: Border.all(color: t.mono ? t.onSurface : t.primary, width: 3),
              )
            : null,
        child: widget.child,
      ),
    );
  }
}

enum BtnKind { filled, tonal, outline, text }

class ZButton extends StatefulWidget {
  final String text;
  final IconData? icon;
  final BtnKind kind;
  final VoidCallback? onTap;
  final bool expand;
  const ZButton(this.text, {super.key, this.icon, this.kind = BtnKind.filled, this.onTap, this.expand = false});

  @override
  State<ZButton> createState() => _ZButtonState();
}

class _ZButtonState extends State<ZButton> {
  bool down = false;

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    final enabled = widget.onTap != null;
    final k = widget.kind;
    final bg = !enabled && (k == BtnKind.filled || k == BtnKind.tonal)
        ? t.surfaceHigh
        : k == BtnKind.filled
        ? t.primary
        : k == BtnKind.tonal
        ? t.primaryContainer
        : Colors.transparent;
    final fg = !enabled
        ? t.onSurfaceVariant
        : k == BtnKind.filled
        ? t.onPrimary
        : k == BtnKind.tonal
        ? t.onPrimaryContainer
        : (t.mono || t.warm)
        ? t.onSurface
        : t.primary;
    final h = t.m3e ? 52.0 : 46.0;
    // M3E: при нажатии таблетка "сплющивается" в скруглённый квадрат
    final radius = t.pillButtons ? (down && t.m3e && t.motion ? t.radiusS : h / 2) : t.radiusS;
    return ZFocus(
      onTap: widget.onTap,
      radius: radius,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => down = true) : null,
        onTapUp: enabled ? (_) => setState(() => down = false) : null,
        onTapCancel: () => setState(() => down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: down && (t.mono || t.warm) && t.motion ? .97 : 1,
          duration: t.fast,
          child: AnimatedContainer(
            duration: t.normal,
            curve: const Cubic(.34, 1.56, .64, 1),
            height: h,
            padding: const EdgeInsets.symmetric(horizontal: 22),
            decoration: BoxDecoration(
              color: down && enabled
                  ? Color.lerp(bg == Colors.transparent ? fg.withValues(alpha: 0) : bg, fg, .12)
                  : bg,
              borderRadius: BorderRadius.circular(radius),
              border: k == BtnKind.outline ? Border.all(color: t.outline.withValues(alpha: .4)) : null,
            ),
            child: Row(
              mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.icon != null) ...[Icon(widget.icon, size: 18, color: fg), const SizedBox(width: 8)],
                Flexible(
                  child: Text(
                    t.t(widget.text),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg, fontSize: 15, fontWeight: t.mono ? FontWeight.w500 : t.strongWeight),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    if (t.classic) return Separator(text);
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8, left: 4),
      child: Text(
        t.mono ? text.toUpperCase() : text,
        style: TextStyle(
          color: t.mono || t.warm ? t.onSurfaceVariant : t.primary,
          fontSize: t.mono ? 12 : 13,
          fontWeight: FontWeight.w700,
          letterSpacing: t.mono ? 1 : .3,
        ),
      ),
    );
  }
}

/// Разделитель "- ТЕКСТ -" из Z.UST 2 (тема "Классика").
class Separator extends StatelessWidget {
  final String text;
  const Separator(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final line = Expanded(child: Container(height: 1, color: Colors.white.withValues(alpha: .08)));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: [
          line,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              text.toUpperCase(),
              style: TextStyle(fontSize: 11, letterSpacing: 1.2, color: Colors.white.withValues(alpha: .35)),
            ),
          ),
          line,
        ],
      ),
    );
  }
}

/// Выбор одного варианта из нескольких (режим, тема).
class Segmented extends StatelessWidget {
  final List<String> items;
  final int selected;
  final ValueChanged<int> onChanged;

  /// Галочка у выбранного; без неё длинные подписи не обрезаются.
  final bool check;
  const Segmented({super.key, required this.items, required this.selected, required this.onChanged, this.check = true});

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    final r = t.pillButtons ? 24.0 : t.radiusS;
    return Container(
      height: 46,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: t.outline),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(r),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: ZFocus(
                  onTap: () => onChanged(i),
                  radius: 0,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(i),
                    child: AnimatedContainer(
                      duration: t.normal,
                      decoration: BoxDecoration(
                        color: i == selected ? (t.mono ? t.onSurface : t.primaryContainer) : Colors.transparent,
                        border: i > 0 ? Border(left: BorderSide(color: t.outline)) : null,
                      ),
                      alignment: Alignment.center,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (i == selected && !t.mono && check) ...[
                            Icon(Icons.check_rounded, size: 16, color: t.onPrimaryContainer),
                            const SizedBox(width: 6),
                          ],
                          Flexible(
                            child: Text(
                              t.t(items[i]),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: i == selected ? t.strongWeight : FontWeight.w400,
                                color: i == selected ? (t.mono ? t.background : t.onPrimaryContainer) : t.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ZSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  const ZSwitch({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    final w = t.mono ? 46.0 : 52.0, h = t.mono ? 24.0 : 32.0;
    final r = t.mono ? 0.0 : h / 2;
    final knob = value ? h - 8 : (t.m3e ? h - 16 : h - 8);
    return GestureDetector(
      onTap: onChanged == null ? null : () => onChanged!(!value),
      child: AnimatedContainer(
        duration: t.normal,
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: value ? t.primary : t.surfaceHigh,
          borderRadius: BorderRadius.circular(r),
          border: Border.all(color: value ? t.primary : t.onSurfaceVariant, width: 2),
        ),
        child: AnimatedAlign(
          duration: t.normal,
          curve: const Cubic(.34, 1.4, .64, 1),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: AnimatedContainer(
            duration: t.normal,
            margin: const EdgeInsets.symmetric(horizontal: 2),
            width: knob,
            height: knob,
            decoration: BoxDecoration(
              color: value ? t.onPrimary : t.onSurfaceVariant,
              borderRadius: BorderRadius.circular(t.mono ? 0 : knob / 2),
            ),
          ),
        ),
      ),
    );
  }
}

class SettingRow extends StatelessWidget {
  final String title;
  final String? hint;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final bool divider;
  const SettingRow({
    super.key,
    required this.title,
    this.hint,
    required this.value,
    this.onChanged,
    this.divider = false,
  });

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    final tap = onChanged == null ? null : () => onChanged!(!value);
    return ZFocus(
      onTap: tap,
      radius: 0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: tap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: divider ? Border(top: BorderSide(color: t.outline)) : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.t(title), style: TextStyle(fontSize: 15, color: t.onSurface)),
                    if (hint != null) ...[
                      const SizedBox(height: 3),
                      Text(hint!, style: TextStyle(fontSize: 12, color: t.onSurfaceVariant)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ExcludeFocus(
                child: ZSwitch(value: value, onChanged: onChanged),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Звёздное небо "Классики": три слоя с разной скоростью, как в Z.UST 2.
class StarsBackground extends StatefulWidget {
  final bool animate;
  const StarsBackground({super.key, this.animate = true});

  @override
  State<StarsBackground> createState() => _StarsBackgroundState();
}

class _StarsBackgroundState extends State<StarsBackground> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 60));

  @override
  void initState() {
    super.initState();
    if (widget.animate) c.repeat();
  }

  @override
  void didUpdateWidget(StarsBackground old) {
    super.didUpdateWidget(old);
    widget.animate ? (c.isAnimating ? null : c.repeat()) : c.stop();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(painter: _StarsPainter(c), size: Size.infinite),
  );
}

class _StarsPainter extends CustomPainter {
  final Animation<double> a;
  _StarsPainter(this.a) : super(repaint: a);

  static final _layers = [
    for (final (count, size, speed, seed) in [(70, 1.0, 100.0, 1), (32, 1.6, 50.0, 2), (14, 2.4, 33.0, 3)])
      (size, speed, [for (var i = 0, r = Random(seed); i < count; i++) Offset(r.nextDouble(), r.nextDouble())]),
  ];

  @override
  void paint(Canvas canvas, Size s) {
    // фон: тёмный с фиолетовым свечением снизу
    canvas.drawRect(
      Offset.zero & s,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 1.1),
          radius: 1.1,
          colors: const [Color(0xFF180A30), Color(0xFF05010A)],
        ).createShader(Offset.zero & s),
    );
    final secs = a.value * 60;
    final p = Paint()..color = Colors.white.withValues(alpha: .8);
    for (final (size, speed, stars) in _layers) {
      final shift = (secs * speed) % s.height;
      for (final o in stars) {
        final y = (o.dy * s.height - shift) % s.height;
        canvas.drawCircle(Offset(o.dx * s.width, y), size / 2, p);
      }
    }
  }

  @override
  bool shouldRepaint(_StarsPainter old) => false;
}

/// Строка, которая открывает окно или шторку.
class NavRow extends StatelessWidget {
  final String title;
  final String? hint;
  final bool divider;
  final VoidCallback onTap;
  const NavRow({super.key, required this.title, this.hint, this.divider = false, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = ZThemeScope.of(context);
    return ZFocus(
      onTap: onTap,
      radius: 0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: divider ? Border(top: BorderSide(color: t.outline)) : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(t.t(title), style: TextStyle(fontSize: 15, color: t.onSurface)),
                    if (hint != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        hint!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: t.onSurfaceVariant),
                      ),
                    ],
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

/// Фон со свечением ("Волна", готовые стили): первый цвет - заливка, остальные - мягкие пятна.
class GlowBackground extends StatefulWidget {
  final List<Color> colors;
  final bool animate;
  final double lit, dim;
  const GlowBackground({super.key, required this.colors, this.animate = true, this.lit = .8, this.dim = 0});

  @override
  State<GlowBackground> createState() => _GlowBackgroundState();
}

class _GlowBackgroundState extends State<GlowBackground> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController(vsync: this, duration: const Duration(seconds: 30));

  @override
  void initState() {
    super.initState();
    if (widget.animate) c.repeat();
  }

  @override
  void didUpdateWidget(GlowBackground old) {
    super.didUpdateWidget(old);
    widget.animate ? (c.isAnimating ? null : c.repeat()) : c.stop();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: widget.lit),
      duration: const Duration(milliseconds: 600),
      builder: (_, lit, _) =>
          CustomPaint(painter: _GlowPainter(c, widget.colors, lit, widget.dim), size: Size.infinite),
    ),
  );
}

class _GlowPainter extends CustomPainter {
  final Animation<double> a;
  final List<Color> colors;
  final double lit, dim;
  _GlowPainter(this.a, this.colors, this.lit, this.dim) : super(repaint: a);

  // центр пятна в долях экрана, размах движения, скорость и сдвиг фазы
  static const _spots = [
    (.2, .25, .12, 1.0, 0.0),
    (.8, .3, .1, -1.0, pi / 2),
    (.65, .85, .14, 1.4, 3.5),
    (.15, .9, .1, -.7, .5),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = colors.first);
    final t = a.value * 2 * pi;
    final r = max(size.width, size.height) * .45;
    for (var i = 1; i < colors.length && i <= _spots.length; i++) {
      final (cx, cy, swing, speed, phase) = _spots[i - 1];
      final ang = t * speed + phase;
      final center = Offset(size.width * (cx + swing * cos(ang)), size.height * (cy + swing * sin(ang * .8)));
      final tint = colors[i];
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              tint.withValues(alpha: .85 * lit),
              tint.withValues(alpha: .35 * lit),
              tint.withValues(alpha: 0),
            ],
            stops: const [0, .5, 1],
          ).createShader(Rect.fromCircle(center: center, radius: r)),
      );
    }
    // мягкое затемнение, чтобы читался текст
    if (dim > 0) canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black.withValues(alpha: dim));
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.lit != lit || old.dim != dim || old.colors != colors;
}
