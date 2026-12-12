// Появление окон и всплывашек: из размытого сжатого пятна в полный размер, как меню в FlClash.

import 'dart:async';
import 'dart:ui' show ImageFilter, lerpDouble;
import 'package:flutter/material.dart';
import '../theme.dart';

/// Растёт из точки `alignment` (низ - "из бара"), размытие уходит по мере раскрытия.
class Emerge extends StatelessWidget {
  final Animation<double> animation;
  final Alignment alignment;
  final Widget child;
  const Emerge({super.key, required this.animation, required this.child, this.alignment = Alignment.bottomCenter});

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    final fromBottom = alignment == Alignment.bottomCenter;
    return AnimatedBuilder(
      animation: curved,
      child: child,
      builder: (context, child) {
        final v = curved.value;
        if (v >= 1) return child!;
        final blur = (1 - v) * 14;
        return Opacity(
          opacity: (v * 1.6).clamp(0.0, 1.0),
          child: Transform.scale(
            scaleX: lerpDouble(fromBottom ? .78 : .86, 1, v),
            scaleY: lerpDouble(fromBottom ? .4 : .86, 1, v),
            alignment: alignment,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// Нижнее окно, которое вырастает из бара. Фон рисуется здесь, чтобы раскрывался вместе с содержимым.
Future<T?> showZSheet<T>(BuildContext context, Widget child, {bool isScrollControlled = true}) {
  final t = ZThemeScope.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    backgroundColor: Colors.transparent,
    elevation: 0,
    sheetAnimationStyle: AnimationStyle(
      duration: Duration(milliseconds: t.motion ? 420 : 0),
      reverseDuration: Duration(milliseconds: t.motion ? 260 : 0),
    ),
    builder: (context) => ZThemeScope(
      theme: t,
      child: Emerge(
        animation: ModalRoute.of(context)!.animation!,
        child: Material(
          color: t.sheet,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(t.radiusL))),
          child: child,
        ),
      ),
    ),
  );
}

/// Диалог, который вырастает из центра.
Future<T?> showZDialog<T>(BuildContext context, WidgetBuilder builder) {
  final t = ZThemeScope.of(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: Colors.black54,
    transitionDuration: Duration(milliseconds: t.motion ? 320 : 0),
    pageBuilder: (context, _, _) => builder(context),
    transitionBuilder: (context, a, _, child) => Emerge(animation: a, alignment: Alignment.center, child: child),
  );
}

OverlayEntry? _toast;

/// Всплывашка над баром: появляется из него и уходит обратно. Новая заменяет старую.
void zToast(BuildContext context, String text, {Duration duration = const Duration(seconds: 2)}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  final t = ZThemeScope.of(context);
  _toast?.remove();
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _Toast(
      theme: t,
      text: text,
      duration: duration,
      onDone: () {
        entry.remove();
        if (_toast == entry) _toast = null;
      },
    ),
  );
  _toast = entry;
  overlay.insert(entry);
}

class _Toast extends StatefulWidget {
  final ZTheme theme;
  final String text;
  final Duration duration;
  final VoidCallback onDone;
  const _Toast({required this.theme, required this.text, required this.duration, required this.onDone});

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.theme.motion ? 360 : 0),
    reverseDuration: Duration(milliseconds: widget.theme.motion ? 240 : 0),
  );
  Timer? timer;

  @override
  void initState() {
    super.initState();
    c.forward();
    timer = Timer(widget.duration, () async {
      await c.reverse();
      widget.onDone();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    return Positioned(
      left: 24,
      right: 24,
      // над плавающим баром
      bottom: MediaQuery.paddingOf(context).bottom + 100,
      child: IgnorePointer(
        child: Center(
          child: Emerge(
            animation: c,
            child: Material(
              color: t.surfaceHigh,
              elevation: 6,
              shape: const StadiumBorder(),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                child: Text(
                  widget.text,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: t.onSurface),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
