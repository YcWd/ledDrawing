import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

typedef AppearanceSettings = ({ThemeMode mode, Color? accent});

class AppearancePreferences {
  const AppearancePreferences();

  Future<File> _file() async {
    final directory = await getApplicationSupportDirectory();
    return File('${directory.path}${Platform.pathSeparator}appearance');
  }

  Future<AppearanceSettings> read() async {
    final file = await _file();
    if (!await file.exists()) return (mode: ThemeMode.system, accent: null);
    final lines = (await file.readAsLines())
        .map((line) => line.trim())
        .toList();
    final mode = switch (lines.firstOrNull) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final hex = lines.elementAtOrNull(1);
    final accent = hex != null && RegExp(r'^[0-9a-fA-F]{8}$').hasMatch(hex)
        ? Color(int.parse(hex, radix: 16) | 0xFF000000)
        : null;
    return (mode: mode, accent: accent);
  }

  Future<void> write(AppearanceSettings value) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('appearance-');
    try {
      final pending = File('${staging.path}${Platform.pathSeparator}mode');
      final accent = value.accent?.toARGB32().toRadixString(16);
      await pending.writeAsString(
        [value.mode.name, ?accent].join('\n'),
        flush: true,
      );
      await pending.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}
