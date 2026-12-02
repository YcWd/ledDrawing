import 'dart:typed_data';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'ops.dart';

// 单页矢量 PDF：纸张长边 420mm 并保持图纸比例，与 Electron 版打印口径一致。
Future<Uint8List> renderPdf(DrawDoc doc) async {
  final fontData = await rootBundle.load('assets/fonts/NotoSansSC-Subset.ttf');
  final pdf = PdfDocument();
  final longest = doc.width > doc.height ? doc.width : doc.height;
  final paperWidth = (420 * doc.width / longest) < 60 ? 60.0 : 420 * doc.width / longest;
  final paperHeight = (420 * doc.height / longest) < 60 ? 60.0 : 420 * doc.height / longest;
  final ptWidth = paperWidth * 72 / 25.4;
  final ptHeight = paperHeight * 72 / 25.4;
  final page = PdfPage(pdf, pageFormat: PdfPageFormat(ptWidth, ptHeight, marginAll: 0));
  final g = page.getGraphics();
  final font = PdfTtfFont(pdf, fontData);
  final scale = ptWidth / doc.width;

  PdfColor color(String hex) {
    final value = hex == 'white' ? '#ffffff' : hex == 'black' ? '#000000' : hex;
    return PdfColor.fromHex(value);
  }

  void strokeLine(double x1, double y1, double x2, double y2, String hex, double width, bool dash) {
    g.setStrokeColor(color(hex));
    g.setLineWidth(width * scale);
    if (dash) {
      g.setLineDashPattern([5, 4]);
    } else {
      g.setLineDashPattern([]);
    }
    g.drawLine(x1 * scale, ptHeight - y1 * scale, x2 * scale, ptHeight - y2 * scale);
    g.strokePath();
    g.setLineDashPattern([]);
  }

  void triangle(double px, double py, double dx, double dy) {
    final nx = -dy, ny = dx;
    g.setFillColor(color(colorDim));
    g.moveTo((px + dx * 8) * scale, ptHeight - (py + dy * 8) * scale);
    g.lineTo((px + dx + nx * 3.5) * scale, ptHeight - (py + dy + ny * 3.5) * scale);
    g.lineTo((px + dx - nx * 3.5) * scale, ptHeight - (py + dy - ny * 3.5) * scale);
    g.closePath();
    g.fillPath();
  }

  for (final op in doc.ops) {
    if (op is LineOp) {
      strokeLine(op.x1, op.y1, op.x2, op.y2, op.color, op.width, op.dash);
    } else if (op is RectOp) {
      if (op.fill != null) {
        g.setFillColor(color(op.fill!));
        g.drawRect(op.x * scale, ptHeight - (op.y + op.h) * scale, op.w * scale, op.h * scale);
        g.fillPath();
      }
      g.setStrokeColor(color(op.color));
      g.setLineWidth(op.width * scale);
      g.drawRect(op.x * scale, ptHeight - (op.y + op.h) * scale, op.w * scale, op.h * scale);
      g.strokePath();
    } else if (op is ArrowOp) {
      strokeLine(op.x1, op.y1, op.x2, op.y2, op.color, op.width, false);
      final dx = op.vertical ? 0.0 : (op.x2 >= op.x1 ? 1.0 : -1.0);
      final dy = op.vertical ? (op.y2 >= op.y1 ? 1.0 : -1.0) : 0.0;
      triangle(op.x1, op.y1, dx, dy);
      triangle(op.x2, op.y2, -dx, -dy);
    } else if (op is TextOp) {
      final size = op.size * scale;
      final estimated = op.value.runes.length * size * 0.55;
      final x = op.anchor == 'start'
          ? op.x * scale
          : op.anchor == 'end'
              ? op.x * scale - estimated
              : op.x * scale - estimated / 2;
      g.setFillColor(color(op.color));
      g.drawString(font, size, op.value, x, ptHeight - op.y * scale);
    }
  }
  return pdf.save();
}
