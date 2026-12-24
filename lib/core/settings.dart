import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import '../services/house_services.dart';
import 'midnight.dart';

enum _Action { appearance, account, alerts, plans }

class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key, required this.onAccount});

  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context) {
    final services = context.findAncestorStateOfType<HouseServicesState>();
    return PopupMenuButton<_Action>(
      key: const ValueKey('settings'),
      tooltip: 'الإعدادات',
      position: PopupMenuPosition.under,
      icon: const Icon(Icons.settings_outlined),
      itemBuilder: (_) => [
        for (final (action, icon, label) in [
          if (services != null) ...[
            (_Action.alerts, Icons.notifications_outlined, 'الإشعارات'),
            (_Action.plans, Icons.workspace_premium_outlined, 'الاشتراكات'),
          ],
          (_Action.appearance, Icons.contrast, 'المظهر'),
          (_Action.account, Icons.person_outline, 'الحساب'),
        ])
          PopupMenuItem<_Action>(
            key: ValueKey(action.name),
            value: action,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon),
                const SizedBox(width: 12),
                Flexible(child: Text(label)),
              ],
            ),
          ),
      ],
      onSelected: (action) {
        if (action == _Action.alerts || action == _Action.plans) {
          services?.settings(notifications: action == _Action.alerts);
          return;
        }
        if (action == _Action.account) {
          onAccount();
          return;
        }
        showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => const _AppearanceSheet(),
        );
      },
    );
  }
}

class _AppearanceSheet extends ConsumerWidget {
  const _AppearanceSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(appearanceProvider);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('المظهر', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, bounds) {
                final wide =
                    bounds.maxWidth >= 330 &&
                    MediaQuery.textScalerOf(context).scale(14) <= 17;
                return Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final (mode, label) in const [
                      (ThemeMode.dark, 'داكن'),
                      (ThemeMode.light, 'فاتح'),
                      (ThemeMode.system, 'حسب النظام'),
                    ])
                      SizedBox(
                        width: wide
                            ? (bounds.maxWidth - 20) / 3
                            : bounds.maxWidth,
                        child: _Choice(
                          mode: mode,
                          label: label,
                          selected: mode == current,
                          compact: !wide,
                          onTap: () async {
                            final saved = await ref
                                .read(appearanceProvider.notifier)
                                .select(mode);
                            if (!saved &&
                                context.mounted &&
                                ref.read(appearanceProvider) == mode) {
                              context.notifyUser(
                                'تعذّر حفظ المظهر. اضغط عليه للمحاولة مجدداً.',
                              );
                            }
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.mode,
    required this.label,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  final ThemeMode mode;
  final String label;
  final bool selected, compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = ClipRRect(
      borderRadius: Midnight.small,
      child: CustomPaint(
        size: Size(compact ? 76 : double.infinity, compact ? 72 : 112),
        painter: _Preview(mode),
      ),
    );
    final title = Text(
      label,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.titleSmall,
    );
    final check = Icon(
      selected ? Icons.check_circle : Icons.radio_button_unchecked,
      color: selected ? context.ink.highlight : context.ink.secondary,
      size: 22,
    );
    return Pressable(
      key: ValueKey('appearance-${mode.name}'),
      selected: selected,
      onTap: onTap,
      child: AnimatedContainer(
        duration: Midnight.speed,
        padding: EdgeInsets.all(selected ? 8 : 9),
        decoration: BoxDecoration(
          color: context.ink.canvas,
          borderRadius: Midnight.radius,
          border: Border.all(
            color: selected ? Midnight.accent : context.ink.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: compact
            ? Row(
                spacing: 10,
                children: [
                  preview,
                  Expanded(child: title),
                  check,
                ],
              )
            : Column(
                spacing: 10,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [preview, title, check],
              ),
      ),
    );
  }
}

// A miniature of the summary, three totals, expense rows and bottom dock.
class _Preview extends CustomPainter {
  const _Preview(this.mode);
  final ThemeMode mode;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 120);
    final paint = Paint();
    void box(
      double x,
      double y,
      double w,
      double h,
      Color color, [
      double r = 3,
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
        paint..color = color,
      );
    }

    void dashboard(Midnight palette) {
      canvas.drawRect(
        const Rect.fromLTWH(0, 0, 100, 120),
        paint..color = palette.canvas,
      );
      box(65, 9, 25, 4, palette.secondary);
      box(10, 8, 6, 6, palette.secondary);
      box(49, 23, 41, 8, palette.text);
      for (var i = 0; i < 3; i++) {
        final x = 8.0 + i * 29;
        box(x, 41, 26, 21, palette.tile, 5);
        box(x + 6, 50, 14, 3, i == 1 ? Midnight.accent : palette.secondary);
      }
      for (final y in [70.0, 84.0]) {
        box(81, y, 10, 10, palette.tile, 5);
        box(50, y + 3, 26, 4, palette.secondary);
        box(10, y + 3, 17, 4, palette.text);
      }
      box(7, 101, 86, 14, palette.tile, 7);
      canvas.drawCircle(
        const Offset(50, 108),
        6,
        paint..color = Midnight.accent,
      );
      for (final x in [17.0, 32.0, 68.0, 83.0]) {
        canvas.drawCircle(Offset(x, 108), 2, paint..color = palette.secondary);
      }
    }

    if (mode != ThemeMode.light) dashboard(const Midnight());
    if (mode == ThemeMode.dark) return;
    if (mode == ThemeMode.system) {
      canvas.clipPath(
        Path()
          ..lineTo(66, 0)
          ..lineTo(34, 120)
          ..lineTo(0, 120)
          ..close(),
      );
    }
    dashboard(Midnight.ivory);
  }

  @override
  bool shouldRepaint(_Preview oldDelegate) => mode != oldDelegate.mode;
}
