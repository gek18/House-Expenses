import 'package:flutter_test/flutter_test.dart';
import 'package:house_expenses/core/launch_screen.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'launch strokes follow progress and reduced motion in ${brightness.name}',
      (tester) async {
        final progress = AnimationController(vsync: tester);
        addTearDown(progress.dispose);
        final dark = brightness == Brightness.dark;
        final ink = dark ? const Color(0xffffffff) : const Color(0xff0b0b0d);
        final bg = dark ? const Color(0xff000000) : const Color(0xfff7f7f8);
        Future<void> render(bool reduced) => tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              platformBrightness: brightness,
              disableAnimations: reduced,
            ),
            child: LaunchScreen(progress),
          ),
        );
        final mark = find.descendant(
          of: find.byType(LaunchScreen),
          matching: find.byType(CustomPaint),
        );
        final canvas = paints..line(color: ink);
        await render(false);
        expect(tester.widget<ColoredBox>(find.byType(ColoredBox)).color, bg);
        expect(mark, canvas);
        expect(mark, paintsExactlyCountTimes(#drawLine, 1));
        progress.value = .25;
        await tester.pump();
        expect(mark, paintsExactlyCountTimes(#drawLine, 3));
        progress.value = 1;
        await tester.pump();
        expect(mark, paintsExactlyCountTimes(#drawLine, 5));
        expect(
          mark,
          paints
            ..line(color: ink)
            ..line(color: ink)
            ..line(color: ink)
            ..line(color: ink)
            ..line(color: const Color(0xffff7900)),
        );
        progress.value = 0;
        await render(true);
        expect(mark, paintsExactlyCountTimes(#drawLine, 5));
      },
    );
  }
}
