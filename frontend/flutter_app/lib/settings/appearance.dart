import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

class AppearancePreferences {
  const AppearancePreferences();

  Future<File> _file() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}${Platform.pathSeparator}appearance');
  }

  Future<ThemeMode> read() async {
    final file = await _file();
    if (!await file.exists()) return ThemeMode.system;
    return switch ((await file.readAsString()).trim()) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> write(ThemeMode mode) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('appearance-');
    try {
      final pending = File('${staging.path}${Platform.pathSeparator}mode');
      await pending.writeAsString(mode.name, flush: true);
      await pending.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}
