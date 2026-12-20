import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The native launch window already displays the spine. Keep the same
/// timeline across Firebase initialization and the first auth event.
class LaunchScreen extends StatelessWidget {
  const LaunchScreen(this.progress, {super.key});

  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: ColoredBox(
        color: dark ? const Color(0xff000000) : const Color(0xfff7f7f8),
        child: Center(
          child: CustomPaint(
            size: const Size.square(120),
            painter: _LaunchMark(
              reduced ? const AlwaysStoppedAnimation(1.0) : progress,
              dark ? const Color(0xffffffff) : const Color(0xff0b0b0d),
            ),
          ),
        ),
      ),
    );
  }
}

class _LaunchMark extends CustomPainter {
  _LaunchMark(this.progress, this.ink) : super(repaint: progress);

  final Animation<double> progress;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 1000);
    final pen = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 60
      ..color = ink;
    canvas.drawLine(const Offset(320, 140), const Offset(320, 860), pen);
    pen.strokeWidth = 50;

    void line(double y, double end, double start, double finish, Color color) {
      final t = ((progress.value - start) / (finish - start)).clamp(0.0, 1.0);
      if (t == 0) return;
      final width = (end - 435) * Curves.easeOutCubic.transform(t);
      pen.color = color.withValues(alpha: (t * 5).clamp(0.0, 1.0));
      canvas.drawLine(Offset(435, y), Offset(435 + width, y), pen);
    }

    line(255, 705, 0, .40, ink);
    line(615, 635, .14, .54, ink);
    line(795, 765, .28, .68, ink);
    line(435, 835, .42, 1, const Color(0xffff7900));
  }

  @override
  bool shouldRepaint(_LaunchMark oldDelegate) =>
      oldDelegate.ink != ink || oldDelegate.progress != progress;
}

