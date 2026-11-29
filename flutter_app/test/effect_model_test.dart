import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:led_structure_studio/effect/model.dart';
import 'package:led_structure_studio/effect/model.dart' as m;
import 'package:led_structure_studio/effect/render.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ScreenConfig 默认值与复制', () {
    final s = ScreenConfig.create(1);
    expect(s.name, '屏体 1');
    expect(s.width, 1050);
    expect(s.height, 340);
    expect(s.shape, 'plane');
    expect(s.content, 'text');
    expect(s.cols, 4);
    expect(s.rows, 2);

    final copy = s.copy();
    expect(copy.id, s.id);
    expect(copy.name, s.name);
    // 深拷贝：修改 copy 不影响原对象
    copy.corners[0][0] = 99;
    copy.mesh['1,1'] = [5, 5];
    expect(s.corners[0][0], 0);
    expect(s.mesh.containsKey('1,1'), isFalse);
  });

  test('surfacePoint 平面形状在中心返回屏体中心', () {
    final s = ScreenConfig.create(1);
    final p = surfacePoint(s, 0.5, 0.5);
    expect(p.dx, closeTo(s.x + s.width / 2, 0.001));
    expect(p.dy, closeTo(s.y + s.height / 2, 0.001));
  });

  test('surfacePoint 四角透视偏移', () {
    final s = ScreenConfig.create(1);
    s.corners[2] = [0.2, 0.2];
    final before = surfacePoint(s, 0.5, 0.5);
    final after = surfacePoint(s, 1, 1);
    // 右下角应向正向偏移
    expect(after.dx, greaterThan(before.dx));
    expect(after.dy, greaterThan(before.dy));
  });

  test('surfacePoint 弧形与折角产生形变', () {
    final curve = ScreenConfig.create(1)..shape = 'curve';
    final fold = ScreenConfig.create(1)..shape = 'fold';
    final plane = ScreenConfig.create(1);
    // 弧形上边缘中点应与平面不同（产生形变）
    final curveMid = surfacePoint(curve, 0.5, 0);
    final planeMid = surfacePoint(plane, 0.5, 0);
    expect(curveMid.dy, isNot(closeTo(planeMid.dy, 0.001)));
    // 折角在两端（u=0）产生形变，中点（u=0.5）无偏移
    final foldEdge = surfacePoint(fold, 0, 0);
    final planeEdge = surfacePoint(plane, 0, 0);
    expect(foldEdge.dy, isNot(closeTo(planeEdge.dy, 0.001)));
    final foldMid = surfacePoint(fold, 0.5, 0);
    expect(foldMid.dy, closeTo(planeMid.dy, 0.001));
  });

  test('boundary 返回闭合轮廓且 contains 命中中心', () {
    final s = ScreenConfig.create(1);
    final points = boundary(s);
    expect(points.length, greaterThan(20));
    final center = surfacePoint(s, 0.5, 0.5);
    expect(m.contains(points, center), isTrue);
    // 远离屏体的点不应命中
    expect(m.contains(points, ui.Offset(-1000, -1000)), isFalse);
  });

  test('localDelta 反向旋转转换', () {
    final s = ScreenConfig.create(1);
    // 无旋转时，位移按宽高归一化
    final d = localDelta(s, s.width, 0);
    expect(d[0], closeTo(1.0, 0.001));
    expect(d[1], closeTo(0.0, 0.001));
  });

  test('颜色转换往返一致', () {
    final c = colorFromHex('#ff3b3b');
    expect(colorToHex(c), '#ff3b3b');
  });

  test('renderScene 空场景可渲染为有效图像', () async {
    final scene = Scene();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    renderScene(canvas, scene, {}, 0, width: 960, height: 540);
    final image = await recorder.endRecording().toImage(960, 540);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    expect(data, isNotNull);
    expect(data!.lengthInBytes, greaterThan(1000));
    image.dispose();
  });

  test('renderScene 多种形状屏体不抛异常', () async {
    final scene = Scene();
    final shapes = ['plane', 'curve', 'fold', 'cylinder', 'free'];
    for (var i = 0; i < shapes.length; i++) {
      scene.screens.add(ScreenConfig.create(i + 2)..shape = shapes[i]);
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    renderScene(canvas, scene, {}, 0, width: 960, height: 540);
    final image = await recorder.endRecording().toImage(960, 540);
    expect(image, isNotNull);
    image.dispose();
  });

  test('renderOverlay 返回控制点', () {
    final scene = Scene();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final handles = renderOverlay(canvas, scene, 1, false, null, width: 960, height: 540);
    expect(handles.length, 4); // 四角控制点
  });

  test('renderOverlay 网格模式返回节点控制点', () {
    final scene = Scene();
    final s = scene.screens.first;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final handles = renderOverlay(canvas, scene, s.id, true, null, width: 960, height: 540);
    expect(handles.length, (s.cols + 1) * (s.rows + 1));
  });
}
