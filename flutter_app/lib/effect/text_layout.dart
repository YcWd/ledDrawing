import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'model.dart';

class _Metrics {
  final double width, ascent, descent;
  _Metrics(this.width, this.ascent, this.descent);
}

_Metrics _measure(String text, double fontSize, ui.Color color, {double? maxWidth}) {
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(
    fontFamily: 'Microsoft YaHei',
    fontSize: fontSize,
    fontWeight: ui.FontWeight.bold,
    textAlign: ui.TextAlign.left,
  ))..pushStyle(ui.TextStyle(color: color, fontSize: fontSize, fontWeight: ui.FontWeight.bold))
    ..addText(text);
  final p = builder.build()..layout(ui.ParagraphConstraints(width: maxWidth ?? 100000));
  final lines = p.computeLineMetrics();
  final ascent = lines.isNotEmpty ? lines.first.ascent : fontSize * 0.8;
  final descent = lines.isNotEmpty ? lines.first.descent : fontSize * 0.2;
  return _Metrics(p.maxIntrinsicWidth, ascent, descent);
}

void _drawText(ui.Canvas canvas, String text, double x, double baseline, double fontSize, ui.Color color, double ascent) {
  final builder = ui.ParagraphBuilder(ui.ParagraphStyle(
    fontFamily: 'Microsoft YaHei',
    fontSize: fontSize,
    fontWeight: ui.FontWeight.bold,
    textAlign: ui.TextAlign.left,
  ))..pushStyle(ui.TextStyle(color: color, fontSize: fontSize, fontWeight: ui.FontWeight.bold))
    ..addText(text);
  final p = builder.build()..layout(ui.ParagraphConstraints(width: 100000));
  canvas.drawParagraph(p, ui.Offset(x, baseline - ascent));
}

class _AreaEntry {
  final String key;
  final ui.Rect area;
  _AreaEntry(this.key, this.area);
}

final Map<int, _AreaEntry> _areaCache = {};

/// 同步读取已缓存的可用文字区域；尚未计算时返回 null。
ui.Rect? cachedTextArea(ScreenConfig s) {
  final cached = _areaCache[s.id];
  if (cached != null && cached.key == jsonKey(s)) return cached.area;
  return null;
}

// 在变形后的轮廓内寻找完整矩形区域，供不跟随变形的平面文字使用。
// 与 Electron 版一致：128×128 掩膜 + 直方图最大矩形，向轮廓内留一格安全边距。
Future<ui.Rect> computeTextArea(ScreenConfig s) async {
  final key = jsonKey(s);
  final cached = _areaCache[s.id];
  if (cached != null && cached.key == key) return cached.area;
  final center = surfacePoint(s, 0.5, 0.5), angle = -s.rotation * math.pi / 180;
  final points = boundary(s).map((p) {
    final dx = p.dx - center.dx, dy = p.dy - center.dy;
    return ui.Offset(
      dx * math.cos(angle) - dy * math.sin(angle) + s.width / 2,
      dx * math.sin(angle) + dy * math.cos(angle) + s.height / 2,
    );
  }).toList();
  final x = points.map((p) => p.dx).reduce((a, b) => a < b ? a : b);
  final y = points.map((p) => p.dy).reduce((a, b) => a < b ? a : b);
  final width = points.map((p) => p.dx).reduce((a, b) => a > b ? a : b) - x;
  final height = points.map((p) => p.dy).reduce((a, b) => a > b ? a : b) - y;
  if (width <= 0 || height <= 0) return ui.Rect.fromLTWH(x, y, 0, 0);

  const size = 128;
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  final path = ui.Path();
  for (var i = 0; i < points.length; i++) {
    final px = (points[i].dx - x) / width * size, py = (points[i].dy - y) / height * size;
    if (i == 0) {
      path.moveTo(px, py);
    } else {
      path.lineTo(px, py);
    }
  }
  path.close();
  canvas.drawPath(path, ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  final image = await recorder.endRecording().toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (data == null) return ui.Rect.fromLTWH(x + width * 0.05, y + height * 0.05, width * 0.9, height * 0.9);
  final pixels = data.buffer.asUint8List();
  bool opaque(int col, int row) => pixels[(row * size + col) * 4 + 3] == 255;

  final heights = List<int>.filled(size, 0);
  var best = [0, 0, 0, 0]; // x, y, width, height
  for (var row = 1; row < size - 1; row++) {
    for (var col = 1; col < size - 1; col++) {
      final inside = opaque(col, row) &&
          opaque(col - 1, row) &&
          opaque(col + 1, row) &&
          opaque(col, row - 1) &&
          opaque(col, row + 1);
      heights[col] = inside ? heights[col] + 1 : 0;
    }
    final stack = <List<int>>[]; // start, height
    for (var col = 0; col <= size; col++) {
      final current = col == size ? 0 : heights[col];
      var start = col;
      while (stack.isNotEmpty && stack.last[1] > current) {
        final item = stack.removeLast();
        start = item[0];
        final candidateWidth = col - item[0];
        if (candidateWidth * item[1] > best[2] * best[3]) {
          best = [item[0], row - item[1] + 1, candidateWidth, item[1]];
        }
      }
      if (current > 0 && (stack.isEmpty || stack.last[1] < current)) {
        stack.add([start, current]);
      }
    }
  }
  final area = ui.Rect.fromLTWH(
    x + best[0] / size * width,
    y + best[1] / size * height,
    best[2] / size * width,
    best[3] / size * height,
  );
  _areaCache[s.id] = _AreaEntry(key, area);
  return area;
}

String jsonKey(ScreenConfig s) => [
      s.width, s.height, s.shape, s.bend,
      s.corners.map((c) => c.join(',')).join(';'),
      s.cols, s.rows,
      s.mesh.entries.map((e) => '${e.key}:${e.value.join(',')}').join(';'),
    ].join('|');

class _Run {
  final String text;
  final double x, y;
  _Run(this.text, this.x, this.y);
}

// 按实际笔画边界计算文字块，整体缩小以适配可用区域，保留对齐与滚动设置。
void drawScreenText(
  ui.Canvas canvas,
  ScreenConfig s,
  double width,
  double height,
  double time, {
  ui.Rect? area,
}) {
  area ??= ui.Rect.fromLTWH(0, 0, width, height);
  if (s.text.trim().isEmpty || area.width <= 0 || area.height <= 0) return;
  final fontSize = height * s.fontSizePercent / 100;
  final padding = (area.width < area.height ? area.width : area.height) * 0.04 + 0.5;
  final innerWidth = math.max(0, area.width - 2 * padding);
  final innerHeight = math.max(0, area.height - 2 * padding);
  if (innerWidth == 0 || innerHeight == 0) return;

  canvas.save();
  final lines = s.text.split('\n');
  final metrics = lines.map((line) => _measure(line, fontSize, s.textColor)).toList();
  final ascent = metrics.map((m) => m.ascent).reduce((a, b) => a > b ? a : b);
  final descent = metrics.map((m) => m.descent).reduce((a, b) => a > b ? a : b);
  final lineHeight = math.max(fontSize * 1.25, ascent + descent);
  final lineWidth = metrics.map((m) => m.width).reduce((a, b) => a > b ? a : b);
  final blockWidth = s.textAlign == 'justify' ? math.max(lineWidth, innerWidth / s.contentZoom) : lineWidth;
  final runs = <_Run>[];
  var left = 0.0, right = blockWidth, top = 0.0;
  var bottom = (lines.length - 1) * lineHeight + ascent + descent;
  for (var i = 0; i < lines.length; i++) {
    final baseline = ascent + i * lineHeight;
    var x = s.textAlign == 'right'
        ? blockWidth - metrics[i].width
        : s.textAlign == 'center'
            ? (blockWidth - metrics[i].width) / 2
            : 0.0;
    final chars = lines[i].runes.toList();
    final justified = s.textAlign == 'justify' && chars.length > 1;
    final pieces = justified ? chars.map(String.fromCharCode).toList() : [lines[i]];
    final widths = pieces.map((piece) => _measure(piece, fontSize, s.textColor)).toList();
    final totalWidth = widths.fold(0.0, (sum, m) => sum + m.width);
    final gap = justified ? math.max(0, (blockWidth - totalWidth) / (pieces.length - 1)) : 0.0;
    for (var j = 0; j < pieces.length; j++) {
      final m = widths[j];
      runs.add(_Run(pieces[j], x, baseline));
      left = math.min(left, x);
      right = math.max(right, x + m.width);
      top = math.min(top, baseline - m.ascent);
      bottom = math.max(bottom, baseline + m.descent);
      x += m.width + gap;
    }
  }
  final inkWidth = right - left, inkHeight = bottom - top;
  final angle = s.textAngle * math.pi / 180;
  final rotatedWidth = math.cos(angle).abs() * inkWidth + math.sin(angle).abs() * inkHeight;
  final rotatedHeight = math.sin(angle).abs() * inkWidth + math.cos(angle).abs() * inkHeight;
  final zoom = s.contentZoom;
  final fit = math.min(1, math.min(innerWidth / (rotatedWidth * zoom), innerHeight / (rotatedHeight * zoom)));
  final scale = fit * zoom;
  final scaledWidth = rotatedWidth * scale, scaledHeight = rotatedHeight * scale;
  final cx = s.textAlign == 'left' || s.textAlign == 'justify'
      ? area.left + padding + scaledWidth / 2
      : s.textAlign == 'right'
          ? area.left + area.width - padding - scaledWidth / 2
          : area.left + area.width / 2;
  final cy = s.textVerticalAlign == 'top'
      ? area.top + padding + scaledHeight / 2
      : s.textVerticalAlign == 'bottom'
          ? area.top + area.height - padding - scaledHeight / 2
          : area.top + area.height / 2;
  canvas.translate(cx, cy);
  canvas.rotate(angle);
  canvas.scale(scale, scale);
  canvas.translate(-(left + right) / 2, -(top + bottom) / 2);

  final scrolling = s.textScroll != 'fixed' && s.textSpeed > 0;
  final span = math.max(inkWidth, innerWidth / scale) + math.max(40, fontSize);
  final phase = scrolling ? time * s.textSpeed % (span * scale) / scale * (s.textScroll == 'forward' ? -1 : 1) : 0.0;
  for (final copy in scrolling ? [-2, -1, 0, 1, 2] : [0]) {
    for (final run in runs) {
      _drawText(canvas, run.text, run.x + phase + copy * span, run.y, fontSize, s.textColor, ascent);
    }
  }
  canvas.restore();
}
