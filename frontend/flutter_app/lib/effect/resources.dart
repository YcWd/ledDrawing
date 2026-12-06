import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

// 本地素材。图片直接解码；视频按固定帧率预解码为静音循环帧序列，
// 与 Electron 版使用静音循环 video 元素的行为一致。
class MediaResource {
  final int id;
  final String name;
  final String kind;
  final String path;
  ui.Image? image;
  List<ui.Image> frames = [];
  List<String> frameFiles = [];
  Directory? temporaryFrames;
  double fps = 10;
  double fileFps = 30;
  bool loading = true;
  String? error;

  MediaResource({
    required this.id,
    required this.name,
    required this.kind,
    required this.path,
  });

  ui.Image? frameAt(double time) {
    if (kind != 'video') return image;
    if (frames.isEmpty) return null;
    final index = (time * fps).floor() % frames.length;
    return frames[index];
  }

  Future<void> release() async {
    image?.dispose();
    for (final frame in frames) {
      frame.dispose();
    }
    try {
      await temporaryFrames?.delete(recursive: true);
    } on FileSystemException {
      // The operating system can also reclaim temporary files.
    }
  }
}

Future<ui.Image> decodeImageBytes(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

Future<ui.Image> decodeImageFile(String path) async =>
    decodeImageBytes(await File(path).readAsBytes());
