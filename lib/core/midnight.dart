import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class Midnight extends ThemeExtension<Midnight> {
  const Midnight({
    this.canvas = background,
    this.text = white,
    this.secondary = muted,
    this.border = line,
    this.highlight = accent,
    this.panel = const Color(0xff1b1b1e),
    this.tile = const Color(0xff242427),
  });
  static const background = Color(0xff0b0b0d);
  static const accent = Color(0xffff7900);
  static const white = Color(0xfff7f7f8);
  static const muted = Color(0xffbdbdc4);
  static const line = Color(0xff414145);
  static const radius = BorderRadius.all(Radius.circular(19));
  static const small = BorderRadius.all(Radius.circular(12));
  static const dock = BorderRadius.all(Radius.circular(30));
  static const speed = Duration(milliseconds: 140);
  static const ivory = Midnight(
    canvas: Color(0xfffffcf3),
    panel: Color(0xfff6f1e6),
    tile: Color(0xffece6da),
    text: background,
    secondary: Color(0xff615e57),
    border: Color(0xffcfc8ba),
    highlight: Color(0xffaa4900),
  );
  final Color canvas, text, secondary, border, highlight, panel, tile;

  @override
  Midnight copyWith({Color? panel, Color? tile}) =>
      Midnight(
        canvas: canvas,
        text: text,
        secondary: secondary,
        border: border,
        highlight: highlight,
        panel: panel ?? this.panel,
        tile: tile ?? this.tile,
      );
  @override
  Midnight lerp(Midnight? other, double t) => other == null
      ? this
      : Midnight(
          canvas: Color.lerp(canvas, other.canvas, t)!,
          text: Color.lerp(text, other.text, t)!,
          secondary: Color.lerp(secondary, other.secondary, t)!,
          border: Color.lerp(border, other.border, t)!,
          highlight: Color.lerp(highlight, other.highlight, t)!,
          panel: Color.lerp(panel, other.panel, t)!,
          tile: Color.lerp(tile, other.tile, t)!,
        );
}

final _notices = Expando<OverlayEntry>();

extension MidnightContext on BuildContext {
  void notifyUser(String message) {
    final overlay = Overlay.of(this);
    final previous = _notices[overlay];
    if (previous != null) {
      previous.remove();
      previous.dispose();
    }
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => Positioned(
        left: 16,
        right: 16,
        top: 0,
        child: IgnorePointer(
          child: SafeArea(
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(seconds: 2),
                onEnd: () {
                  if (_notices[overlay] == entry) {
                    _notices[overlay] = null;
                    entry.remove();
                    entry.dispose();
                  }
                },
                builder: (_, value, child) => Opacity(
                  opacity: ((1 - value) * 6).clamp(0, 1),
                  child: child,
                ),
                child: Material(
                  color: context.ink.tile,
                  borderRadius: Midnight.small,
                  elevation: 4,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(message, textAlign: TextAlign.center),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    _notices[overlay] = entry;
    overlay.insert(entry);
  }

  Midnight get ink => Theme.of(this).extension<Midnight>()!;
}

final midnightTheme = _theme(const Midnight(), Brightness.dark);
final ivoryTheme = _theme(Midnight.ivory, Brightness.light);

ThemeData _theme(Midnight colors, Brightness brightness) {
  final dark = brightness == Brightness.dark;
  const shape = RoundedRectangleBorder(borderRadius: Midnight.small);
  final border = OutlineInputBorder(
    borderRadius: Midnight.small,
    borderSide: BorderSide(color: colors.border),
  );
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Midnight.accent,
        brightness: brightness,
      ).copyWith(
        primary: colors.highlight,
        onPrimary: colors.canvas,
        secondary: colors.highlight,
        onSecondary: colors.canvas,
        primaryContainer: colors.panel,
        onPrimaryContainer: colors.text,
        secondaryContainer: dark ? const Color(0xff492710) : const Color(0xffffe3ca),
        onSecondaryContainer: dark ? const Color(0xffffb478) : colors.highlight,
        surface: colors.canvas,
        onSurface: colors.text,
        onSurfaceVariant: colors.secondary,
        surfaceContainer: colors.panel,
        surfaceContainerLow: colors.panel,
        surfaceContainerHigh: colors.panel,
        surfaceContainerHighest: colors.tile,
        surfaceTint: Colors.transparent,
        outline: colors.border,
        outlineVariant: colors.border,
      );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: 'Plex',
    extensions: [colors],
    splashFactory: NoSplash.splashFactory,
    scaffoldBackgroundColor: colors.canvas,
  );
  final type = base.textTheme;
  return base.copyWith(
    textTheme: type.copyWith(
      headlineMedium: type.headlineMedium!.copyWith(
        fontWeight: FontWeight.w700,
      ),
      headlineSmall: type.headlineSmall!.copyWith(fontWeight: FontWeight.w700),
      titleLarge: type.titleLarge!.copyWith(fontWeight: FontWeight.w700),
      titleMedium: type.titleMedium!.copyWith(fontWeight: FontWeight.w600),
      labelLarge: type.labelLarge!.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: 16,
      ),
    ),
    appBarTheme: AppBarThemeData(
      systemOverlayStyle: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      backgroundColor: colors.canvas,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Plex',
        fontWeight: FontWeight.w700,
        fontSize: 22,
        color: colors.text,
      ),
    ),
    dividerTheme: DividerThemeData(color: colors.border, thickness: 0.7),
    cardTheme: CardThemeData(
      elevation: 0,
      color: colors.panel,
      shape: const RoundedRectangleBorder(borderRadius: Midnight.radius),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.panel,
      shape: const RoundedRectangleBorder(borderRadius: Midnight.radius),
    ),
    popupMenuTheme: PopupMenuThemeData(color: colors.tile, shape: shape),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: colors.panel,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: Midnight.accent, width: 1.6),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 52),
        shape: shape,
        backgroundColor: Midnight.accent,
        foregroundColor: Midnight.background,
        textStyle: const TextStyle(
          fontFamily: 'Plex',
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 52),
        shape: shape,
        foregroundColor: colors.text,
        backgroundColor: colors.panel,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(shape),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Midnight.background
              : colors.text,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? Midnight.accent : colors.panel,
        ),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: colors.secondary,
      subtitleTextStyle: TextStyle(
        fontFamily: 'Plex',
        color: colors.secondary,
        fontSize: 14,
      ),
    ),
    expansionTileTheme: ExpansionTileThemeData(
      iconColor: colors.highlight,
      collapsedIconColor: colors.secondary,
    ),
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      borderRadius: Midnight.radius,
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          Color.lerp(context.ink.panel, context.ink.tile, .32)!,
          context.ink.panel,
        ],
      ),
    ),
    child: child,
  );
}

class HouseMark extends StatelessWidget {
  const HouseMark({super.key, this.size = 34});
  final double size;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _Mark());
}

class _Mark extends CustomPainter {
  const _Mark();
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 32);
    final paint = Paint()
      ..color = Midnight.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6
      ..strokeJoin = StrokeJoin.miter;
    c.drawPath(
      Path()
        ..moveTo(3, 29)
        ..lineTo(3, 14)
        ..lineTo(16, 3)
        ..lineTo(29, 14)
        ..lineTo(29, 29),
      paint,
    );
  }

  @override
  bool shouldRepaint(_Mark oldDelegate) => false;
}

class Pressable extends StatelessWidget {
  const Pressable({
    super.key,
    required this.child,
    required this.onTap,
    this.selected = false,
  });
  final Widget child;
  final VoidCallback? onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: Midnight.radius,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: child,
        ),
      ),
    ),
  );
}

class VillaArt extends StatelessWidget {
  const VillaArt({super.key});
  @override
  Widget build(BuildContext context) => DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [context.ink.canvas.withAlpha(0), context.ink.canvas],
        stops: [.68, 1],
      ),
    ),
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            context.ink.canvas,
            Colors.transparent,
            Colors.transparent,
            context.ink.canvas,
          ],
          stops: [0, .055, .9, 1],
        ),
      ),
      child: Image.asset(
        'assets/villa.png',
        color: Theme.of(context).brightness == Brightness.light
            ? context.ink.canvas
            : null,
        colorBlendMode: BlendMode.difference,
        cacheWidth:
            (MediaQuery.sizeOf(context).width.clamp(0, 680) *
                    .59 *
                    MediaQuery.devicePixelRatioOf(context))
                .ceil()
                .clamp(1, 1402),
        fit: BoxFit.cover,
        alignment: Alignment.centerLeft,
        excludeFromSemantics: true,
      ),
    ),
  );
}
