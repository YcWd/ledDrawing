import 'dart:typed_data';
import 'dart:ui' as ui;

// 图纸操作集。SVG 预览/导出、PNG 栅格化与 PDF 共用同一份原始指令，
// 避免三种输出之间出现口径差异。

const String colorModule = '#cc2222';
const String colorFrame = '#666666';
const String colorSteel = '#333333';
const String colorDim = '#228822';

ui.Color hexColor(String hex) {
  final value = hex == 'white' ? '#ffffff' : hex == 'black' ? '#000000' : hex;
  return ui.Color(int.parse('FF${value.replaceFirst('#', '')}', radix: 16));
}

abstract class DrawOp {
  void toSvg(StringBuffer buffer);
  void paint(ui.Canvas canvas, double scale);
}

class LineOp extends DrawOp {
  final double x1, y1, x2, y2, width;
  final String color;
  final bool dash;
  LineOp(this.x1, this.y1, this.x2, this.y2, [this.color = colorDim, this.dash = false, this.width = 0.9]);

  @override
  void toSvg(StringBuffer b) {
    b.write('<line x1="$x1" y1="$y1" x2="$x2" y2="$y2" stroke="$color" stroke-width="$width"');
    if (dash) b.write(' stroke-dasharray="5 4"');
    b.write('/>');
  }

  @override
  void paint(ui.Canvas canvas, double scale) {
    final paint = ui.Paint()
      ..color = hexColor(color)
      ..strokeWidth = width * scale
      ..style = ui.PaintingStyle.stroke;
    if (!dash) {
      canvas.drawLine(ui.Offset(x1 * scale, y1 * scale), ui.Offset(x2 * scale, y2 * scale), paint);
      return;
    }
    final length = (ui.Offset(x2 - x1, y2 - y1).distance) * scale;
    final step = 9 * scale;
    for (double d = 0; d < length; d += step) {
      final t0 = d / length, t1 = (d + 5 * scale).clamp(0, length) / length;
      canvas.drawLine(
        ui.Offset((x1 + (x2 - x1) * t0) * scale, (y1 + (y2 - y1) * t0) * scale),
        ui.Offset((x1 + (x2 - x1) * t1) * scale, (y1 + (y2 - y1) * t1) * scale),
        paint,
      );
    }
  }
}

class RectOp extends DrawOp {
  final double x, y, w, h, width;
  final String color;
  final String? fill;
  RectOp(this.x, this.y, this.w, this.h, this.color, [this.width = 1.1, this.fill]);

  @override
  void toSvg(StringBuffer b) {
    b.write('<rect x="$x" y="$y" width="$w" height="$h" fill="${fill ?? 'none'}" stroke="$color" stroke-width="$width"/>');
  }

  @override
  void paint(ui.Canvas canvas, double scale) {
    final rect = ui.Rect.fromLTWH(x * scale, y * scale, w * scale, h * scale);
    if (fill != null) {
      canvas.drawRect(rect, ui.Paint()..color = hexColor(fill!)..style = ui.PaintingStyle.fill);
    }
    final paint = ui.Paint()
      ..color = hexColor(color)
      ..strokeWidth = width * scale
      ..style = ui.PaintingStyle.stroke;
    canvas.drawRect(rect, paint);
  }
}

class TextOp extends DrawOp {
  final double x, y, size;
  final String value, color, anchor;
  TextOp(this.x, this.y, this.value, [this.size = 12, this.color = colorDim, this.anchor = 'middle']);

  @override
  void toSvg(StringBuffer b) {
    final escaped = value.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    b.write('<text x="$x" y="$y" font-size="$size" fill="$color" text-anchor="$anchor">$escaped</text>');
  }

  @override
  void paint(ui.Canvas canvas, double scale) {
    final fontSize = size * scale;
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(textAlign: ui.TextAlign.left, fontSize: fontSize),
    )
      ..pushStyle(ui.TextStyle(color: hexColor(color), fontSize: fontSize))
      ..addText(value);
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    // SVG text anchors are relative to the text itself, not the paragraph box.
    final anchorOffset = switch (anchor) {
      'middle' => paragraph.longestLine / 2,
      'end' => paragraph.longestLine,
      _ => 0.0,
    };
    canvas.drawParagraph(
      paragraph,
      ui.Offset(
        x * scale - anchorOffset,
        y * scale - paragraph.alphabeticBaseline,
      ),
    );
  }
}

class ArrowOp extends DrawOp {
  final double x1, y1, x2, y2, width;
  final String color;
  final bool vertical;
  ArrowOp(this.x1, this.y1, this.x2, this.y2, [this.width = 0.9, this.color = colorDim, this.vertical = false]);

  @override
  void toSvg(StringBuffer b) {
    final axis = vertical ? 'V $y2' : 'H $x2';
    b.write('<path d="M $x1,$y1 $axis" fill="none" stroke="$color" stroke-width="$width" marker-start="url(#arrow)" marker-end="url(#arrow)"/>');
  }

  @override
  void paint(ui.Canvas canvas, double scale) {
    final paint = ui.Paint()
      ..color = hexColor(color)
      ..strokeWidth = width * scale
      ..style = ui.PaintingStyle.stroke;
    canvas.drawLine(ui.Offset(x1 * scale, y1 * scale), ui.Offset(x2 * scale, y2 * scale), paint);
    final fill = ui.Paint()..color = hexColor(color)..style = ui.PaintingStyle.fill;
    final dx = vertical ? 0.0 : (x2 >= x1 ? 1.0 : -1.0);
    final dy = vertical ? (y2 >= y1 ? 1.0 : -1.0) : 0.0;
    for (final sign in [1.0, -1.0]) {
      final px = (sign > 0 ? x1 : x2) * scale;
      final py = (sign > 0 ? y1 : y2) * scale;
      final ax = dx * sign, ay = dy * sign;
      final nx = -ay, ny = ax;
      final path = ui.Path()
        ..moveTo(px + ax * 8 * scale, py + ay * 8 * scale)
        ..lineTo(px + ax * 1 * scale + nx * 3.5 * scale, py + ay * 1 * scale + ny * 3.5 * scale)
        ..lineTo(px + ax * 1 * scale - nx * 3.5 * scale, py + ay * 1 * scale - ny * 3.5 * scale)
        ..close();
      canvas.drawPath(path, fill);
    }
  }
}

class DrawDoc {
  final double width;
  final double height;
  final List<DrawOp> ops;
  final String label;

  DrawDoc({required this.width, required this.height, required this.ops, required this.label});

  String toSvg() {
    final b = StringBuffer();
    b.write('<svg xmlns="http://www.w3.org/2000/svg" width="${width.toStringAsFixed(0)}" height="${height.toStringAsFixed(0)}" viewBox="0 0 ${width.toStringAsFixed(0)} ${height.toStringAsFixed(0)}" role="img" aria-label="LED 屏结构工程示意图"><title>LED 屏结构工程示意图</title><defs><marker id="arrow" viewBox="0 0 8 8" refX="1" refY="4" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M 8 0 L 0 4 L 8 8 Z" fill="$colorDim"/></marker></defs><rect width="100%" height="100%" fill="white"/><g font-family="Microsoft YaHei, SimSun, sans-serif">');
    for (final op in ops) {
      op.toSvg(b);
    }
    b.write('</g></svg>');
    return b.toString();
  }

  Future<Uint8List> toPng(int longEdge) async {
    final ratio = longEdge / (width > height ? width : height);
    final w = (width * ratio).round(), h = (height * ratio).round();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const ui.Color(0xffffffff));
    final scale = w / width;
    for (final op in ops) {
      op.paint(canvas, scale);
    }
    final image = await recorder.endRecording().toImage(w, h);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  }
}
