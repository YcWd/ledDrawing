import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class RecordStorage {
  RecordStorage(String owner, String kind)
    : _key = '${base64Url.encode(utf8.encode(owner))}/$kind';

  final String _key;
  static final _memory = <String, Map<String, dynamic>>{};
  static const freshness = Duration(minutes: 2);

  static bool fresh(Map<String, dynamic>? entry) {
    final time = entry?['time'];
    return time is int &&
        DateTime.now().millisecondsSinceEpoch - time < freshness.inMilliseconds;
  }

  Future<File> _file(String slot) async => File(
    p.join(
      (await getApplicationSupportDirectory()).path,
      'records',
      _key,
      '$slot.json',
    ),
  );

  Future<Map<String, dynamic>?> read(String slot) async {
    final key = '$_key/$slot';
    if (_memory[key] case final entry?) return entry;
    try {
      final entry = jsonDecode(
        await (await _file(slot)).readAsString(),
      ) as Map<String, dynamic>;
      return _memory[key] ??= entry;
    } on Exception {
      return null;
    } on TypeError {
      return null;
    }
  }

  Future<void> write(String slot, Map<String, dynamic> entry) async {
    final key = '$_key/$slot';
    if (slot != 'pending') _memory[key] = entry;
    try {
      final file = await _file(slot);
      await file.parent.create(recursive: true);
      final staging = await file.parent.createTemp();
      try {
        final pending = File(p.join(staging.path, 'data.json'));
        await pending.writeAsString(jsonEncode(entry), flush: true);
        await pending.rename(file.path);
        if (slot == 'pending') _memory[key] = entry;
      } finally {
        await staging.delete(recursive: true);
      }
    } on Exception {
      if (slot == 'pending') rethrow;
    }
  }

  Future<void> clearPending() async {
    final file = await _file('pending');
    try {
      await file.delete();
    } on PathNotFoundException {
      // Already removed.
    }
    _memory.remove('$_key/pending');
  }
}
