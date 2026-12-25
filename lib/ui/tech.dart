import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Visual do app: painel azul com trilhas de circuito, ciano e violeta da
/// marca. Os nomes antigos (navy, ink, pale...) seguem valendo nas telas que já
/// existiam.
const background = Color(0xFF0D2234);
const panel = Color(0xFF14334B);
const panelHigh = Color(0xFF1B435F);
const navy = Color(0xFF0A1B2A);
const navy2 = Color(0xFF1A4060);
const blue = Color(0xFF35D0F0);
const violet = Color(0xFFB39DFF);
const green = Color(0xFF43E0A0);
const yellow = Color(0xFFFFC95C);
const danger = Color(0xFFFF8A7D);
const ink = Color(0xFFEDF7FC);
const muted = Color(0xFFA9C6D8);
const line = Color(0xFF2E617F);
const pale = Color(0xFF102B40);

const greenTint = Color(0xFF15463F);
const yellowTint = Color(0xFF453C24);
const redTint = Color(0xFF4A2B31);

const displayFont = 'ChakraPetch';

ThemeData techTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: blue,
        brightness: Brightness.dark,
      ).copyWith(
        primary: blue,
        onPrimary: navy,
        secondary: violet,
        onSecondary: navy,
        secondaryContainer: const Color(0xFF235573),
        onSecondaryContainer: ink,
        tertiary: yellow,
        error: danger,
        onError: navy,
        surface: panel,
        onSurface: ink,
        onSurfaceVariant: muted,
        outline: line,
        outlineVariant: line,
        surfaceContainerLowest: background,
        surfaceContainerLow: panel,
        surfaceContainer: panel,
        surfaceContainerHigh: panel,
        surfaceContainerHighest: panelHigh,
      );
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: color, width: width),
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Roboto',
  );
  const button = TextStyle(
    fontFamily: displayFont,
    fontWeight: FontWeight.w700,
    fontSize: 14.5,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  return base.copyWith(
    scaffoldBackgroundColor: background,
    dividerColor: line,
    appBarTheme: const AppBarTheme(
      backgroundColor: navy,
      foregroundColor: ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: displayFont,
        fontWeight: FontWeight.w700,
        fontSize: 20,
        color: ink,
      ),
    ),
    cardTheme: CardThemeData(
      color: panel,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        textStyle: button,
        shape: shape,
        minimumSize: const Size(44, 46),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        textStyle: button,
        shape: shape,
        foregroundColor: blue,
        side: const BorderSide(color: Color(0xFF3F86A6)),
        minimumSize: const Size(44, 46),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(textStyle: button, foregroundColor: blue),
    ),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: panelHigh,
      contentTextStyle: TextStyle(color: ink),
      behavior: SnackBarBehavior.floating,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: line),
      ),
      titleTextStyle: const TextStyle(
        fontFamily: displayFont,
        fontWeight: FontWeight.w700,
        fontSize: 20,
        color: ink,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: panel,
      showDragHandle: true,
    ),
    popupMenuTheme: const PopupMenuThemeData(color: panelHigh),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: pale,
      selectedColor: const Color(0xFF235573),
      side: const BorderSide(color: line),
      labelStyle: const TextStyle(color: ink, fontSize: 13),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: pale,
      labelStyle: const TextStyle(color: muted),
      hintStyle: const TextStyle(color: Color(0xFF7FA0B5)),
      helperStyle: const TextStyle(color: muted, fontSize: 12),
      helperMaxLines: 3,
      errorMaxLines: 3,
      suffixStyle: const TextStyle(color: muted),
      prefixIconColor: muted,
      suffixIconColor: muted,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: border(line),
      enabledBorder: border(line),
      focusedBorder: border(blue, 1.6),
      errorBorder: border(danger),
      focusedErrorBorder: border(danger, 1.6),
    ),
  );
}

/// Trilhas de placa de circuito, bem discretas, atrás do conteúdo.
class CircuitPainter extends CustomPainter {
  const CircuitPainter({this.opacity = .22, this.seed = 7});
  final double opacity;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(seed);
    const cell = 46.0;
    for (var row = 0; row * cell < size.height + cell; row++) {
      var x = -random.nextDouble() * 90;
      while (x < size.width) {
        final run = 40 + random.nextDouble() * 130;
        final step = (random.nextInt(3) - 1) * cell / 2;
        final y = row * cell + random.nextInt(3) * 9;
        if (random.nextDouble() < .58) {
          final color = (random.nextInt(4) == 0 ? violet : blue).withValues(
            alpha: opacity * (.35 + random.nextDouble() * .65),
          );
          final path = Path()
            ..moveTo(x, y)
            ..lineTo(x + run * .5, y)
            ..lineTo(x + run * .5 + step.abs(), y + step)
            ..lineTo(x + run + step.abs(), y + step);
          canvas.drawPath(
            path,
            Paint()
              ..color = color
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.1,
          );
          canvas.drawCircle(
            Offset(x + run + step.abs(), y + step),
            2.6,
            Paint()..color = color,
          );
        }
        x += run + 34 + random.nextDouble() * 60;
      }
    }
  }

  @override
  bool shouldRepaint(covariant CircuitPainter old) =>
      old.opacity != opacity || old.seed != seed;
}

/// Cabeçalho de cada guia, com as trilhas ao fundo.
class TechHeader extends StatelessWidget {
  const TechHeader({
    super.key,
    required this.icon,
    required this.label,
    required this.title,
    this.subtitle,
    this.children = const [],
  });
  final IconData icon;
  final String label, title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFF3F86A6)),
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1B4A68), Color(0xFF14334B), Color(0xFF2A3261)],
      ),
    ),
    child: Stack(
      children: [
        const Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(painter: CircuitPainter(opacity: .3)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, color: blue, size: 19),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        color: blue,
                        fontFamily: displayFont,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                style: const TextStyle(
                  color: ink,
                  fontFamily: displayFont,
                  fontSize: 24,
                  height: 1.12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  subtitle!,
                  style: const TextStyle(color: muted, height: 1.4),
                ),
              ],
              if (children.isNotEmpty) const SizedBox(height: 14),
              ...children,
            ],
          ),
        ),
      ],
    ),
  );
}

class TechPanel extends StatelessWidget {
  const TechPanel({
    super.key,
    this.title,
    this.icon,
    this.trailing,
    this.accent,
    required this.children,
  });
  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final Color? accent;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(top: 12),
    shape: accent == null
        ? null
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: accent!),
          ),
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) ...[
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, color: accent ?? blue, size: 20),
                  const SizedBox(width: 9),
                ],
                Expanded(
                  child: Text(
                    title!,
                    style: const TextStyle(
                      fontFamily: displayFont,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
          ],
          ...children,
        ],
      ),
    ),
  );
}

/// Linha "rótulo ... valor".
class ValueRow extends StatelessWidget {
  const ValueRow(
    this.label,
    this.value, {
    super.key,
    this.strong = false,
    this.color,
  });
  final String label, value;
  final bool strong;
  final Color? color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(color: strong ? ink : muted, height: 1.3),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          value,
          style: TextStyle(
            color: color ?? ink,
            fontFamily: displayFont,
            fontWeight: FontWeight.w700,
            fontSize: strong ? 18 : 15,
          ),
        ),
      ],
    ),
  );
}

class Notice extends StatelessWidget {
  const Notice(this.text, {super.key, this.color = yellow, this.icon});
  final String text;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 8),
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(
      color: Color.alphaBlend(color.withValues(alpha: .13), panel),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: .55)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon ?? Icons.info_outline, color: color, size: 18),
        const SizedBox(width: 9),
        Expanded(
          child: Text(text, style: const TextStyle(color: ink, height: 1.35)),
        ),
      ],
    ),
  );
}

/// Coluna única no celular, duas colunas quando há espaço.
class FieldGrid extends StatelessWidget {
  const FieldGrid({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final width = c.maxWidth >= 580 ? (c.maxWidth - 12) / 2 : c.maxWidth;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    },
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool destructive = true,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const ValueKey('confirm-action'),
            onPressed: () => Navigator.pop(context, true),
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: danger,
                    foregroundColor: navy,
                  )
                : null,
            child: Text(action),
          ),
        ],
      ),
    ) ==
    true;

void notify(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Para buscar sem depender de acento nem de maiúscula.
String searchKey(String s) {
  const from = 'áàâãäéèêëíìîïóòôõöúùûüç', to = 'aaaaaeeeeiiiiooooouuuuc';
  var t = s.toLowerCase();
  for (var i = 0; i < from.length; i++) {
    t = t.replaceAll(from[i], to[i]);
  }
  return t;
}
