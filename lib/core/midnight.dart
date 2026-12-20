import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class Midnight extends ThemeExtension<Midnight> {
  const Midnight({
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
  final Color panel, tile;

  @override
  Midnight copyWith({Color? panel, Color? tile}) =>
      Midnight(panel: panel ?? this.panel, tile: tile ?? this.tile);
  @override
  Midnight lerp(Midnight? other, double t) => other == null
      ? this
      : Midnight(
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

final midnightTheme = _theme();
ThemeData _theme() {
  const colors = Midnight();
  const shape = RoundedRectangleBorder(borderRadius: Midnight.small);
  const border = OutlineInputBorder(
    borderRadius: Midnight.small,
    borderSide: BorderSide(color: Midnight.line),
  );
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Midnight.accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: Midnight.accent,
        onPrimary: Midnight.background,
        secondary: Midnight.accent,
        onSecondary: Midnight.background,
        primaryContainer: colors.panel,
        onPrimaryContainer: Midnight.white,
        secondaryContainer: const Color(0xff492710),
        onSecondaryContainer: const Color(0xffffb478),
        surface: Midnight.background,
        onSurface: Midnight.white,
        onSurfaceVariant: Midnight.muted,
        surfaceContainer: colors.panel,
        surfaceContainerLow: colors.panel,
        surfaceContainerHigh: colors.panel,
        surfaceContainerHighest: colors.tile,
        surfaceTint: Colors.transparent,
        outline: Midnight.line,
        outlineVariant: Midnight.line,
      );
  final base = ThemeData(
    colorScheme: scheme,
    fontFamily: 'Plex',
    extensions: const [colors],
    splashFactory: NoSplash.splashFactory,
    scaffoldBackgroundColor: Midnight.background,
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
    appBarTheme: const AppBarThemeData(
      systemOverlayStyle: SystemUiOverlayStyle.light,
      backgroundColor: Midnight.background,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Plex',
        fontWeight: FontWeight.w700,
        fontSize: 22,
        color: Midnight.white,
      ),
    ),
    dividerTheme: const DividerThemeData(color: Midnight.line, thickness: 0.7),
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
        foregroundColor: Midnight.white,
        backgroundColor: colors.panel,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: const WidgetStatePropertyAll(shape),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Midnight.background
              : Midnight.white,
        ),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? Midnight.accent : colors.panel,
        ),
      ),
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: Midnight.muted,
      subtitleTextStyle: TextStyle(
        fontFamily: 'Plex',
        color: Midnight.muted,
        fontSize: 14,
      ),
    ),
    expansionTileTheme: const ExpansionTileThemeData(
      iconColor: Midnight.accent,
      collapsedIconColor: Midnight.muted,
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
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        colors: [Color(0x000b0b0d), Midnight.background],
        stops: [.68, 1],
      ),
    ),
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Midnight.background,
            Colors.transparent,
            Colors.transparent,
            Midnight.background,
          ],
          stops: [0, .055, .9, 1],
        ),
      ),
      child: Image.asset(
        'assets/villa.png',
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
