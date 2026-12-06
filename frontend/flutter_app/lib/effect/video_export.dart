import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:ffmpeg_kit_flutter_new_converter_gpl/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_converter_gpl/return_code.dart';
import 'package:path/path.dart' as p;
import 'model.dart';
import 'render.dart';
import 'resources.dart';

String _q(String path) => '"${path.replaceAll('\\', '/')}"';

Future<bool> _run(String command) async {
  final session = await FFmpegKit.execute(command);
  final code = await session.getReturnCode();
  if (ReturnCode.isSuccess(code)) return true;
  final logs = await session.getLogs();
  throw Exception(logs.isNotEmpty ? logs.last.getMessage() : '视频处理失败');
}

// 从本地视频抽取 30fps 帧文件（导出用），并抽稀解码为预览帧。
Future<MediaResource> prepareVideo(MediaResource resource) async {
  final dir = await Directory.systemTemp.createTemp('led_video_');
  resource.temporaryFrames = dir;
  final pattern = p.join(dir.path, 'frame_%05d.png');
  final session = await FFmpegKit.executeWithArguments([
    '-y',
    '-i',
    resource.path,
    '-vf',
    'fps=30',
    '-vsync',
    '0',
    '-q:v',
    '3',
    pattern,
  ]);
  if (!ReturnCode.isSuccess(await session.getReturnCode())) {
    throw const FormatException('视频素材无法读取。');
  }
  final files =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.png'))
          .map((f) => f.path)
          .toList()
        ..sort();
  resource.frameFiles = files;
  if (files.isEmpty) throw const FormatException('视频素材没有可用画面。');
  resource.fileFps = 30;
  // 预览最多保留 300 帧，按整段视频均匀抽稀，保持完整循环时长。
  final step = math.max(1, (files.length / 300).ceil());
  for (var i = 0; i < files.length; i += step) {
    resource.frames.add(await decodeImageFile(files[i]));
  }
  resource.fps = 30 / step;
  resource.loading = false;
  return resource;
}

Future<MediaResource> loadImageResource(MediaResource resource) async {
  resource.image = await decodeImageFile(resource.path);
  resource.loading = false;
  return resource;
}

class ExportSettings {
  final int longEdge;
  final int duration;
  final String format;
  ExportSettings({required this.longEdge, required this.duration, required this.format});
}

class VideoExportResult {
  final Uint8List bytes;
  final int width;
  final int height;
  VideoExportResult(this.bytes, this.width, this.height);
}

// 按真实时长逐帧渲染合成画布，再交给本地 FFmpeg 编码为无声视频。
Future<VideoExportResult> exportVideo({
  required Scene scene,
  required Map<int, MediaResource> resources,
  required ExportSettings settings,
  required void Function(double progress) onProgress,
  required bool Function() canceled,
}) async {
  final scale = settings.longEdge == 0 ? 1.0 : settings.longEdge / (scene.width > scene.height ? scene.width : scene.height);
  final width = (scene.width * scale).round() ~/ 2 * 2;
  final height = (scene.height * scale).round() ~/ 2 * 2;
  if (width < 2 || height < 2) throw Exception('导出尺寸无效。');
  if (settings.format == 'mp4' &&
      ((width + 15) ~/ 16) * ((height + 15) ~/ 16) > 36864) {
    throw Exception('MP4 画面过大，请将导出分辨率设为长边 2560 或更小。');
  }
  final dir = await Directory.systemTemp.createTemp('led_export_');
  final total = settings.duration * 30;
  final frameCache = <int, ui.Image>{};
  final frameIndexes = <int, int>{};
  final usedVideos = <int>{
    ...scene.screens.where((s) => s.content == 'video' && s.resource != null).map((s) => s.resource!),
  };
  try {
    for (var i = 0; i < total; i++) {
      if (canceled()) throw Exception('已取消视频导出');
      final time = i / 30;
      for (final id in usedVideos) {
        final resource = resources[id];
        if (resource == null || resource.frameFiles.isEmpty) continue;
        final index = (time * resource.fileFps).floor() % resource.frameFiles.length;
        final existing = frameCache[id];
        if (existing == null || frameIndexes[id] != index) {
          existing?.dispose();
          frameCache[id] = await decodeImageFile(resource.frameFiles[index]);
          frameIndexes[id] = index;
        }
      }
      // 用磁盘帧覆盖内存预览帧，保证导出使用 30fps 的原始时序。
      final exportResources = <int, MediaResource>{};
      for (final entry in resources.entries) {
        final copy = entry.value;
        if (usedVideos.contains(entry.key) && copy.frameFiles.isNotEmpty) {
          final frame = frameCache[entry.key];
          if (frame != null) {
            final r = MediaResource(id: copy.id, name: copy.name, kind: 'image', path: copy.path);
            r.image = frame;
            r.loading = false;
            exportResources[entry.key] = r;
          } else {
            exportResources[entry.key] = copy;
          }
        } else {
          exportResources[entry.key] = copy;
        }
      }
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      renderScene(canvas, scene, exportResources, time, width: width.toDouble(), height: height.toDouble());
      final image = await recorder.endRecording().toImage(width, height);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data != null) {
        await File(p.join(dir.path, 'frame_${i.toString().padLeft(5, '0')}.png'))
            .writeAsBytes(data.buffer.asUint8List());
      }
      image.dispose();
      onProgress((i + 1) / total);
    }
    if (canceled()) throw Exception('已取消视频导出');
    final out = p.join(dir.path, settings.format == 'mp4' ? 'out.mp4' : 'out.webm');
    final codec = settings.format == 'mp4'
        ? '-c:v libx264 -preset veryfast -crf 18 -pix_fmt yuv420p'
        : '-c:v libvpx -b:v 8M -pix_fmt yuv420p';
    await _run('-y -framerate 30 -i ${_q(p.join(dir.path, 'frame_%05d.png'))} $codec -an -r 30 ${_q(out)}');
    final bytes = await File(out).readAsBytes();
    return VideoExportResult(bytes, width, height);
  } finally {
    for (final image in frameCache.values) {
      image.dispose();
    }
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  }
}

Future<void> cancelEncoding() async {
  await FFmpegKit.cancel();
}
