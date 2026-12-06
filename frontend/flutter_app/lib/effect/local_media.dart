import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

typedef LocalMediaLink = ({String path, String? bookmark});

class LocalMediaLinks {
  const LocalMediaLinks();

  static const _desktop = MethodChannel('led_structure_studio/desktop');

  Future<LocalMediaLink> capture(String path) async {
    String? bookmark;
    if (Platform.isMacOS) {
      try {
        bookmark = await _desktop.invokeMethod<String>(
          'createMediaBookmark',
          path,
        );
      } on PlatformException {
        // The original file may still be accessible during this editing session.
      } on MissingPluginException {
        // The desktop channel is unavailable in widget tests.
      }
    }
    return (path: path, bookmark: bookmark);
  }

  Future<T> withFile<T>(
    LocalMediaLink link,
    Future<T> Function(LocalMediaLink resolved) read,
  ) async {
    final bookmark = link.bookmark;
    if (bookmark == null || !Platform.isMacOS) return read(link);
    final resolved = await _desktop.invokeMapMethod<String, String>(
      'openMediaBookmark',
      bookmark,
    );
    if (resolved == null) throw const FileSystemException('素材无法读取。');
    try {
      return await read((
        path: resolved['path']!,
        bookmark: resolved['bookmark'] ?? bookmark,
      ));
    } finally {
      await _desktop.invokeMethod<void>(
        'closeMediaBookmark',
        resolved['token'],
      );
    }
  }

  Future<File> _file(String owner, String project, String key) async {
    final support = await getApplicationSupportDirectory();
    String encode(String value) => base64Url.encode(utf8.encode(value));
    return File(
      p.join(
        support.path,
        'video_media',
        encode(owner),
        encode(project),
        '${encode(key)}.json',
      ),
    );
  }

  Future<LocalMediaLink?> read(String owner, String project, String key) async {
    final file = await _file(owner, project, key);
    if (!await file.exists()) return null;
    final data = jsonDecode(await file.readAsString());
    if (data is! Map ||
        data['path'] is! String ||
        (data['bookmark'] != null && data['bookmark'] is! String))
      return null;
    return (
      path: data['path'] as String,
      bookmark: data['bookmark'] as String?,
    );
  }

  Future<void> write(
    String owner,
    String project,
    String key,
    LocalMediaLink link,
  ) async {
    final file = await _file(owner, project, key);
    await file.parent.create(recursive: true);
    final staging = await file.parent.createTemp('media-');
    try {
      final pending = File(p.join(staging.path, 'link.json'));
      await pending.writeAsString(
        jsonEncode({'path': link.path, 'bookmark': link.bookmark}),
        flush: true,
      );
      await pending.rename(file.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }
}
