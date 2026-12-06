import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// Stores the macOS session in the app's Application Support directory.
class MacSessionFile {
  const MacSessionFile();

  Future<File> _file() async {
    final support = await getApplicationSupportDirectory();
    return File(path.join(support.path, 'cloud-session', 'session.json'));
  }

  Future<String?> read() async {
    final file = await _file();
    try {
      return await file.readAsString();
    } on PathNotFoundException {
      return null;
    }
  }

  Future<void> write(String value) async {
    final file = await _file();
    final directory = await file.parent.create(recursive: true);
    await _setMode(directory, '700');
    final staging = await directory.createTemp('write-');
    try {
      final pending = File(path.join(staging.path, 'session.json'));
      await pending.writeAsString(value, flush: true);
      await _setMode(pending, '600');
      await pending.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }

  Future<void> delete() async {
    final file = await _file();
    try {
      await file.delete();
    } on PathNotFoundException {
      // The session was already removed.
    }
  }

  static Future<void> _setMode(FileSystemEntity entry, String mode) async {
    final result = await Process.run('/bin/chmod', [mode, entry.path]);
    if (result.exitCode != 0) {
      throw FileSystemException(
        'Could not restrict session file access',
        entry.path,
      );
    }
  }
}
