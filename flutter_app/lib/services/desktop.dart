import 'dart:io';
import 'dart:typed_data';
import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;

// 本地保存与素材选择。与 Electron 版一样只访问用户显式选择的文件，
// 取消时不写入任何内容。

String _home() => Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '.';

String defaultDirectory(bool video) {
  if (Platform.isMacOS) return p.join(_home(), video ? 'Movies' : 'Pictures');
  if (Platform.isWindows) return p.join(_home(), video ? 'Videos' : 'Pictures');
  return _home();
}

Future<String?> saveFileDialog({
  required String suggestedName,
  required String format,
  required bool video,
  required Uint8List bytes,
}) async {
  final location = await getSaveLocation(
    suggestedName: '$suggestedName.$format',
    initialDirectory: defaultDirectory(video),
    acceptedTypeGroups: [
      XTypeGroup(
        label: '${format.toUpperCase()} ${video ? '视频' : '图纸'}',
        extensions: [format],
      ),
    ],
  );
  if (location == null) return null;
  final file = File(location.path);
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

Future<String?> openMediaDialog({required bool video}) async {
  final group = video
      ? const XTypeGroup(label: '视频', extensions: ['mp4', 'webm', 'mov', 'm4v', 'avi', 'mkv'])
      : const XTypeGroup(label: '图片', extensions: ['png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp']);
  final file = await openFile(acceptedTypeGroups: [group]);
  return file?.path;
}
