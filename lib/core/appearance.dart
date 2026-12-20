import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

Future<File> _preference() async {
  final directory = await getApplicationSupportDirectory();
  return File('${directory.path}/appearance');
}

Future<ThemeMode> loadAppearance() async {
  try {
    final file = await _preference();
    if (await file.exists()) {
      final name = await file.readAsString();
      for (final mode in ThemeMode.values) {
        if (mode.name == name) return mode;
      }
    }
  } catch (_) {
    // An unavailable preference must never block sign-in.
  }
  return ThemeMode.system;
}

final initialAppearanceProvider = Provider((ref) => ThemeMode.system);
final appearanceProvider =
    NotifierProvider<Appearance, ThemeMode>(Appearance.new);

class Appearance extends Notifier<ThemeMode> {
  Future<bool> _pending = Future.value(true);

  @override
  ThemeMode build() => ref.watch(initialAppearanceProvider);

  Future<bool> select(ThemeMode mode) {
    state = mode;
    // Serialize rapid selections so an older write cannot win.
    return _pending = _pending.then((_) async {
      try {
        final file = await _preference();
        final temp = File('${file.path}.tmp');
        await temp.writeAsString(mode.name, flush: true);
        await temp.rename(file.path);
        return true;
      } catch (_) {
        return false;
      }
    });
  }
}
