import 'package:flutter_test/flutter_test.dart';
import 'package:led_structure_studio/drawing/drawing_doc.dart';
import 'package:led_structure_studio/drawing/model.dart';
import 'package:led_structure_studio/drawing/power.dart';
import 'package:led_structure_studio/drawing/ops.dart';
import 'package:led_structure_studio/drawing/pdf_export.dart';
import 'package:led_structure_studio/effect/model.dart' as effect;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('默认参数与参考基准一致', () {
    final model = computeModel(DrawParams());
    expect(model.width, 7040);
    expect(model.height, 3840);
    expect(model.outerWidth, 7140);
    expect(model.outerHeight, 3940);
    expect(model.resolution, '3784×2064');
    expect(model.weight.toStringAsFixed(1), '144.7');
  });

  test('竖装与内嵌式口径', () {
    final p = DrawParams()
      ..vertical = true
      ..gap = 30
      ..cols = 10
      ..rows = 5
      ..mw = 320
      ..mh = 160;
    final model = computeModel(p);
    expect(model.width, 1600);
    expect(model.height, 1600);
    expect(model.embedded, isTrue);
    expect(model.frameLength, 0);
  });

  test('非法参数保持原校验文案', () {
    final p = DrawParams()
      ..cols = 0;
    expect(() => computeModel(p), throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('1–200'))));
  });

  test('电源分组参考 22×24 / 320×160 / 每台6块 / 横向3列', () {
    final p = DrawParams()
      ..cols = 22
      ..rows = 24
      ..mw = 320
      ..mh = 160
      ..modulesPerSupply = 6
      ..powerGroupColumns = 3;
    final info = computePower(computeModel(p));
    expect(info.groups.length, 88);
    expect(info.capacity, 6);
    expect(info.regions, 8);
    expect(info.total, 528);
  });

  test('图纸尺寸与 SVG 输出', () {
    final doc = renderDrawing(computeModel(DrawParams()), 'combined');
    expect(doc.width, 1600);
    expect(doc.height > 540, isTrue);
    final svg = doc.toSvg();
    expect(svg, contains('<svg'));
    expect(svg, contains('整屏尺寸 7040×3840mm'));
    expect(svg, contains('marker-start="url(#arrow)"'));
  });

  test('电源图纸包含分组与支路', () {
    final doc = renderPower(computeModel(DrawParams()));
    expect(doc.toSvg(), contains('LED 电源连接图'));
    expect(doc.ops.whereType<RectOp>().length, greaterThan(0));
  });

  test('PDF 为单页矢量输出', () async {
    final bytes = await renderPdf(renderDrawing(computeModel(DrawParams()), 'modules'));
    expect(bytes.length, greaterThan(1000));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('PNG 栅格化为有效图像', () async {
    final doc = renderDrawing(computeModel(DrawParams()), 'combined');
    final bytes = await doc.toPng(4800);
    expect(bytes.length, greaterThan(5000));
    expect(bytes.take(8).toList(), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  });

  test('曲面与四角变形坐标', () {
    final s = effect.ScreenConfig.create(1);
    final before = effect.surfacePoint(s, 0.5, 0.5);
    s.corners[2] = [100, 50];
    final after = effect.surfacePoint(s, 0.5, 0.5);
    expect(after.dx > before.dx, isTrue);
    expect(after.dy > before.dy, isTrue);
  });
}
