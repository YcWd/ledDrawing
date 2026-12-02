import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:led_structure_studio/effect/model.dart';
import 'package:led_structure_studio/effect/render.dart';
import 'package:led_structure_studio/effect/video_export.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('mac 端到端视频导出（MP4 与 WebM 编码）', (tester) async {
    // 构造一个含多个屏体、含文字内容的场景
    final scene = Scene();
    final s = scene.screens.first;
    s.content = 'text';
    s.text = 'LED 测试';
    // 再添加一个彩条屏体
    final s2 = ScreenConfig.create(2);
    s2.content = 'colorbar';
    scene.screens.add(s2);

    final settings = ExportSettings(longEdge: 1280, duration: 1, format: 'mp4');
    var progress = 0.0;
    var canceled = false;

    final mp4 = (await tester.runAsync(() async {
      return exportVideo(
        scene: scene,
        resources: {},
        settings: settings,
        onProgress: (p) => progress = p,
        canceled: () => canceled,
      );
    }))!;

    expect(mp4.bytes.length, greaterThan(1000));
    expect(progress, greaterThan(0.9));
    // MP4 头字节 ftyp box
    expect(String.fromCharCodes(mp4.bytes.sublist(4, 8)), 'ftyp');

    // WebM 编码
    final webmSettings = ExportSettings(longEdge: 1280, duration: 1, format: 'webm');
    final webm = (await tester.runAsync(() async {
      return exportVideo(
        scene: scene,
        resources: {},
        settings: webmSettings,
        onProgress: (p) {},
        canceled: () => false,
      );
    }))!;
    expect(webm.bytes.length, greaterThan(1000));
    // WebM EBML 头 0x1A45DFA3
    expect(webm.bytes.sublist(0, 4), [0x1A, 0x45, 0xDF, 0xA3]);

    // 验证 PNG 栅格化链路在真实环境也可用
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    renderScene(canvas, scene, {}, 0, width: 1280, height: 720);
    final img = await recorder.endRecording().toImage(1280, 720);
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    expect(png, isNotNull);
    expect(png!.lengthInBytes, greaterThan(1000));
    img.dispose();
  });
}
