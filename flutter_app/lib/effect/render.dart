import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'model.dart';
import 'resources.dart';
import 'text_layout.dart';

const List<String> bars = ['#ffffff', '#ffe636', '#36e5ed', '#4cde72', '#ef4bca', '#ed4856', '#3d61e9'];

ui.Color _hex(String value) => colorFromHex(value);

ui.Offset _lerpOffset(ui.Offset a, ui.Offset b, double t) => ui.Offset(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t);

void _fitMedia(ui.Canvas canvas, ui.Image media, double width, double height, String fit, double zoom) {
  final sw = media.width.toDouble(), sh = media.height.toDouble();
  if (fit == 'stretch') {
    canvas.drawImageRect(media, ui.Rect.fromLTWH(0, 0, sw, sh),
        ui.Rect.fromLTWH((1 - zoom) * width / 2, (1 - zoom) * height / 2, width * zoom, height * zoom), ui.Paint());
    return;
  }
  final ratio = (fit == 'cover' ? math.max(width / sw, height / sh) : math.min(width / sw, height / sh)) * zoom;
  canvas.drawImageRect(
    media,
    ui.Rect.fromLTWH(0, 0, sw, sh),
    ui.Rect.fromLTWH((width - sw * ratio) / 2, (height - sh * ratio) / 2, sw * ratio, sh * ratio),
    ui.Paint(),
  );
}

void _brightness(ui.Canvas canvas, ui.Rect rect, double value) {
  if (value >= 1) {
    canvas.drawRect(rect, ui.Paint()..color = ui.Color.fromRGBO(255, 255, 255, ((value - 1) * 0.55).clamp(0, 0.75)));
  } else if (value < 1) {
    canvas.drawRect(rect, ui.Paint()..color = ui.Color.fromRGBO(0, 0, 0, ((1 - value) * 0.85).clamp(0, 0.95)));
  }
}

void _label(ui.Canvas canvas, String text, double x, double y, double size, ui.Color color) {
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(
    fontFamily: 'Microsoft YaHei',
    fontSize: size,
    textAlign: ui.TextAlign.center,
  ))..pushStyle(ui.TextStyle(color: color, fontSize: size, fontFamily: 'Microsoft YaHei'))
    ..addText(text);
  final p = builder.build()..layout(ui.ParagraphConstraints(width: 4000));
  canvas.drawParagraph(p, ui.Offset(x - p.maxIntrinsicWidth / 2, y - size));
}

ui.Picture _contentPicture(ScreenConfig s, Map<int, MediaResource> resources, double time) {
  final w = math.max(64, math.min(1920, s.width.round())).toDouble();
  final h = math.max(32, math.min(1080, s.height.round())).toDouble();
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawRect(ui.Rect.fromLTWH(0, 0, w, h), ui.Paint()..color = s.textBackground);
  final resource = resources[s.resource ?? -1];
  if ((s.content == 'image' || s.content == 'video') && resource != null) {
    final image = resource.frameAt(time);
    if (image != null) _fitMedia(canvas, image, w, h, s.fit, s.contentZoom);
  }
  if (s.content == 'text' && s.textFollowShape) {
    drawScreenText(canvas, s, w, h, time, area: ui.Rect.fromLTWH(0, 0, w, h));
  }
  if (s.content == 'bars') {
    for (var i = 0; i < bars.length; i++) {
      canvas.drawRect(
        ui.Rect.fromLTWH(i * w / bars.length, 0, w / bars.length + 1, h),
        ui.Paint()..color = _hex(bars[i]),
      );
    }
  }
  if ((s.content == 'image' || s.content == 'video') && resource == null) {
    _label(canvas, '请上传屏内素材', w / 2, h / 2, 24, const ui.Color(0xFF8EABC7));
  }
  return recorder.endRecording();
}

ui.Path _polygon(List<ui.Offset> points) {
  final path = ui.Path();
  for (var i = 0; i < points.length; i++) {
    if (i == 0) {
      path.moveTo(points[i].dx, points[i].dy);
    } else {
      path.lineTo(points[i].dx, points[i].dy);
    }
  }
  path.close();
  return path;
}

void _triangle(
  ui.Canvas canvas,
  ui.Picture texture,
  List<ui.Offset> source,
  List<ui.Offset> target,
  double texWidth,
  double texHeight,
) {
  final a = source[0], b = source[1], c = source[2];
  final p = target[0], q = target[1], r = target[2];
  final det = (b.dx - a.dx) * (c.dy - a.dy) - (c.dx - a.dx) * (b.dy - a.dy);
  if (det.abs() < 0.0001) return;
  final A = ((q.dx - p.dx) * (c.dy - a.dy) - (r.dx - p.dx) * (b.dy - a.dy)) / det;
  final B = ((q.dy - p.dy) * (c.dy - a.dy) - (r.dy - p.dy) * (b.dy - a.dy)) / det;
  final C = ((r.dx - p.dx) * (b.dx - a.dx) - (q.dx - p.dx) * (c.dx - a.dx)) / det;
  final D = ((r.dy - p.dy) * (b.dx - a.dx) - (q.dy - p.dy) * (c.dx - a.dx)) / det;
  final e = p.dx - A * a.dx - C * a.dy;
  final f = p.dy - B * a.dx - D * a.dy;
  final center = ui.Offset((p.dx + q.dx + r.dx) / 3, (p.dy + q.dy + r.dy) / 3);
  final expanded = target.map((t) {
    final dx = t.dx - center.dx, dy = t.dy - center.dy;
    final d = math.sqrt(dx * dx + dy * dy);
    return d == 0 ? t : ui.Offset(t.dx + dx / d * 0.45, t.dy + dy / d * 0.45);
  }).toList();
  canvas.save();
  canvas.clipPath(_polygon(expanded));
  canvas.transform(Float64List.fromList([A, B, 0, 0, C, D, 0, 0, 0, 0, 1, 0, e, f, 0, 1]));
  canvas.drawPicture(texture);
  canvas.restore();
}

// 绘制带箭头的自定义标注或尺寸标注。
void drawAnnotation(ui.Canvas canvas, ui.Offset a, ui.Offset b, String label, ui.Color color, double size) {
  canvas.save();
  final paint = ui.Paint()..color = color..strokeWidth = 2..style = ui.PaintingStyle.stroke;
  canvas.drawLine(a, b, paint);
  final angle = math.atan2(b.dy - a.dy, b.dx - a.dx);
  for (final item in [
    [a, angle],
    [b, angle + math.pi],
  ]) {
    final point = item[0] as ui.Offset;
    final theta = item[1] as double;
    final p1 = ui.Offset(point.dx + math.cos(theta - 0.4) * 12, point.dy + math.sin(theta - 0.4) * 12);
    final p2 = ui.Offset(point.dx + math.cos(theta + 0.4) * 12, point.dy + math.sin(theta + 0.4) * 12);
    final path = ui.Path()
      ..moveTo(point.dx, point.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();
    canvas.drawPath(path, ui.Paint()..color = color..style = ui.PaintingStyle.fill);
  }
  final x = (a.dx + b.dx) / 2, y = (a.dy + b.dy) / 2 - 12;
  _label(canvas, label, x, y, size, const ui.Color(0xFF101624));
  _label(canvas, label, x, y, size, color);
  canvas.restore();
}

// 预览和导出共用场景合成，不将选择框与控制点写入导出图像。
void renderScene(
  ui.Canvas canvas,
  Scene scene,
  Map<int, MediaResource> resources,
  double time, {
  required double width,
  required double height,
}) {
  canvas.save();
  canvas.scale(width / scene.width, height / scene.height);
  canvas.drawRect(ui.Rect.fromLTWH(0, 0, scene.width, scene.height), ui.Paint()..color = scene.backgroundColor);
  final bg = resources[scene.background ?? -1];
  if (bg != null) {
    final image = bg.frameAt(time);
    if (image != null) {
      canvas.save();
      _fitMedia(canvas, image, scene.width, scene.height, scene.backgroundFit, scene.backgroundZoom);
      _brightness(canvas, ui.Rect.fromLTWH(0, 0, scene.width, scene.height), scene.backgroundBrightness);
      canvas.restore();
    }
  }
  for (final s in scene.screens) {
    final points = boundary(s);
    final texture = _contentPicture(s, resources, time);
    final texWidth = math.max(64, math.min(1920, s.width.round())).toDouble();
    final texHeight = math.max(32, math.min(1080, s.height.round())).toDouble();
    canvas.save();
    final path = _polygon(points);
    if (s.shadow) {
      canvas.save();
      canvas.translate(0, 10);
      canvas.drawPath(path, ui.Paint()..color = const ui.Color(0xA0000000)..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, 24));
      canvas.restore();
    }
    canvas.drawPath(path, ui.Paint()..color = s.borderColor..style = ui.PaintingStyle.fill);
    if (s.border > 0) {
      canvas.drawPath(path, ui.Paint()
        ..color = s.borderColor
        ..strokeWidth = s.border * 2
        ..style = ui.PaintingStyle.stroke
        ..strokeJoin = ui.StrokeJoin.round);
    }
    canvas.clipPath(path);
    canvas.save();
    canvas.clipPath(path);
    final flat = (s.shape == 'plane' || s.shape == 'free') &&
        s.corners.every((p) => p.every((v) => v == 0)) &&
        s.mesh.isEmpty;
    if (flat) {
      canvas.save();
      canvas.translate(s.x + s.width / 2, s.y + s.height / 2);
      canvas.rotate(s.rotation * math.pi / 180);
      canvas.translate(-s.width / 2, -s.height / 2);
      canvas.drawPicture(texture);
      canvas.restore();
    }
    final columns = flat ? 0 : math.max(16, s.cols * 3);
    final rows = flat ? 0 : math.max(4, s.rows * 2);
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < columns; col++) {
        final uv = [
          [col / columns, row / rows],
          [(col + 1) / columns, row / rows],
          [(col + 1) / columns, (row + 1) / rows],
          [col / columns, (row + 1) / rows],
        ];
        final source = uv.map((p) => ui.Offset(p[0] * texWidth, p[1] * texHeight)).toList();
        final target = uv.map((p) => surfacePoint(s, p[0], p[1])).toList();
        _triangle(canvas, texture, [source[0], source[1], source[2]], [target[0], target[1], target[2]], texWidth, texHeight);
        _triangle(canvas, texture, [source[0], source[2], source[3]], [target[0], target[2], target[3]], texWidth, texHeight);
      }
    }
    if (s.content == 'text' && !s.textFollowShape) {
      final center = surfacePoint(s, 0.5, 0.5);
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(s.rotation * math.pi / 180);
      canvas.translate(-s.width / 2, -s.height / 2);
      drawScreenText(
        canvas,
        s,
        s.width,
        s.height,
        time,
        area: cachedTextArea(s) ?? ui.Rect.fromLTWH(0, 0, s.width, s.height),
      );
      canvas.restore();
    }
    _brightness(canvas, ui.Rect.fromLTWH(s.x, s.y, s.width, s.height), s.brightness);
    canvas.restore();
    canvas.restore();
    if (s.dimensions) {
      final topLeft = surfacePoint(s, 0, 0), topRight = surfacePoint(s, 1, 0), bottomRight = surfacePoint(s, 1, 1);
      drawAnnotation(canvas, ui.Offset(topLeft.dx, topLeft.dy - 35), ui.Offset(topRight.dx, topRight.dy - 35),
          '${s.physicalWidth.toInt()} mm', s.annotationColor, s.annotationSize);
      drawAnnotation(canvas, ui.Offset(topRight.dx + 40, topRight.dy), ui.Offset(bottomRight.dx + 40, bottomRight.dy),
          '${s.physicalHeight.toInt()} mm', s.annotationColor, s.annotationSize);
    }
  }
  for (final a in scene.annotations) {
    drawAnnotation(canvas, a.start, a.end, a.label, a.color, a.size);
  }
  canvas.restore();
}

// 控制点仅绘制在透明的编辑覆盖层。
List<Handle> renderOverlay(
  ui.Canvas canvas,
  Scene scene,
  int? selected,
  bool mesh,
  SceneAnnotation? draft, {
  required double width,
  required double height,
}) {
  canvas.save();
  canvas.scale(width / scene.width, height / scene.height);
  final handles = <Handle>[];
  final matched = scene.screens.where((item) => item.id == selected);
  final s = matched.isEmpty ? null : matched.first;
  if (s != null) {
    canvas.drawPath(_polygon(boundary(s)), ui.Paint()
      ..color = const ui.Color(0xFF5DB7FF)
      ..strokeWidth = 2
      ..style = ui.PaintingStyle.stroke);
    if (mesh) {
      for (var r = 0; r <= s.rows; r++) {
        final path = ui.Path();
        for (var c = 0; c <= s.cols; c++) {
          final p = surfacePoint(s, c / s.cols, r / s.rows);
          if (c == 0) {
            path.moveTo(p.dx, p.dy);
          } else {
            path.lineTo(p.dx, p.dy);
          }
        }
        canvas.drawPath(path, ui.Paint()..color = const ui.Color(0xAA6FC5FF)..strokeWidth = 1..style = ui.PaintingStyle.stroke);
      }
      for (var c = 0; c <= s.cols; c++) {
        final path = ui.Path();
        for (var r = 0; r <= s.rows; r++) {
          final p = surfacePoint(s, c / s.cols, r / s.rows);
          if (r == 0) {
            path.moveTo(p.dx, p.dy);
          } else {
            path.lineTo(p.dx, p.dy);
          }
        }
        canvas.drawPath(path, ui.Paint()..color = const ui.Color(0xAA6FC5FF)..strokeWidth = 1..style = ui.PaintingStyle.stroke);
      }
      for (var r = 0; r <= s.rows; r++) {
        for (var c = 0; c <= s.cols; c++) {
          final p = surfacePoint(s, c / s.cols, r / s.rows);
          handles.add(Handle(p, key: '$c,$r'));
        }
      }
    } else {
      for (final uv in [
        [0.0, 0.0],
        [1.0, 0.0],
        [1.0, 1.0],
        [0.0, 1.0],
      ]) {
        final index = [
          [0.0, 0.0],
          [1.0, 0.0],
          [1.0, 1.0],
          [0.0, 1.0],
        ].indexOf(uv);
        handles.add(Handle(surfacePoint(s, uv[0], uv[1]), index: index));
      }
    }
    for (final p in handles) {
      canvas.drawCircle(p.point, 7, ui.Paint()..color = const ui.Color(0xFF4DA6FF));
      canvas.drawCircle(p.point, 7,
          ui.Paint()..color = const ui.Color(0xFFFFFFFF)..style = ui.PaintingStyle.stroke..strokeWidth = 1);
    }
  }
  if (draft != null) drawAnnotation(canvas, draft.start, draft.end, draft.label, draft.color, draft.size);
  canvas.restore();
  return handles;
}

class Handle {
  final ui.Offset point;
  final int? index;
  final String? key;
  Handle(this.point, {this.index, this.key});
}
