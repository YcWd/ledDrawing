import 'dart:ui' as ui;
import 'model.dart';
import 'ops.dart';

String _viewLabel(String view) => view == 'power' ? 'LED电源连接图' : const {
      'combined': '完整图',
      'modules': '模组排列图',
      'steel': '钢结构图',
    }[view] ?? '完整图';

// 使用真实尺寸比例绘制模组排列、钢结构与标注，生成独立图纸指令集。
DrawDoc renderDrawing(DrawModel m, String view) {
  final p = m.params;
  final scale = 500 / (m.outerWidth > m.outerHeight ? m.outerWidth : m.outerHeight);
  final w = m.width * scale, h = m.height * scale, gap = p.gap * scale;
  final sheetWidth = view == 'combined' ? 1600.0 : 820.0;
  final sheetHeight = (h + 2 * gap + 330) > 540 ? h + 2 * gap + 330 : 540.0;
  final ops = <DrawOp>[];

  void line(double x1, double y1, double x2, double y2, [String color = colorDim, bool dash = false]) {
    ops.add(LineOp(x1, y1, x2, y2, color, dash));
  }

  void rect(double x, double y, double width, double height, String color) {
    ops.add(RectOp(x, y, width, height, color));
  }

  void text(double x, double y, String value, [double size = 12, String color = colorDim, String anchor = 'middle']) {
    ops.add(TextOp(x, y, value, size, color, anchor));
  }

  void horizontal(double x1, double x2, double edge, double y, String value, [double size = 13]) {
    line(x1, edge, x1, y - 5);
    line(x2, edge, x2, y - 5);
    ops.add(ArrowOp(x1, y, x2, y, 0.9, colorDim, false));
    text((x1 + x2) / 2, y - 8, value, size);
  }

  void vertical(double y1, double y2, double edge, double x, String value, [bool left = false]) {
    line(edge, y1, x + (left ? -5 : 5), y1);
    line(edge, y2, x + (left ? -5 : 5), y2);
    ops.add(ArrowOp(x, y1, x, y2, 0.9, colorDim, true));
    text(x + (left ? -9 : 9), (y1 + y2) / 2 + 4, value, 12, colorDim, left ? 'end' : 'start');
  }

  void panel(double x, bool steel) {
    final y = 210 + gap;
    final title = steel ? 'LED 钢结构示意图' : 'LED 模组排列图';
    text(x + w / 2, 112, '$title${p.vertical ? '（竖装）' : ''}', 17, steel ? colorSteel : colorModule);
    if (steel) {
      final tube = p.tubeW * scale;
      for (var i = 0; i < p.htubes; i++) {
        final ty = p.htubes == 1 ? (h - tube) / 2 : i * (h - tube) / (p.htubes - 1);
        rect(x, y + ty, w, tube, colorSteel);
      }
      for (var i = 0; i < m.verticalCount; i++) {
        final tx = m.verticalCount == 1 ? (w - tube) / 2 : i * (w - tube) / (m.verticalCount - 1);
        rect(x + tx, y, tube, h, colorSteel);
        line(x + tx + tube / 2, y, x + tx + tube / 2, y + h, '#aa7711', true);
      }
      if (!m.embedded) {
        final fw = p.frameW * scale;
        rect(x - gap, y - gap, w + gap * 2, fw, colorModule);
        rect(x - gap, y + h + gap - fw, w + gap * 2, fw, colorModule);
        rect(x - gap, y - gap, fw, h + gap * 2, colorModule);
        rect(x + w + gap - fw, y - gap, fw, h + gap * 2, colorModule);
      }
      if (m.verticalCount > 1) {
        final bayWidth = w / (m.verticalCount - 1);
        final indices = bayWidth < 35 ? <int>{0, m.verticalCount - 2} : List<int>.generate(m.verticalCount - 1, (i) => i);
        for (final i in indices) {
          horizontal(x + bayWidth * i, x + bayWidth * (i + 1), y, y - 19, fmt(m.bay), 10);
        }
      }
    } else {
      rect(x, y, w, h, colorModule);
      for (var col = 1; col < p.cols; col++) {
        line(x + col * m.mw * scale, y, x + col * m.mw * scale, y + h, colorModule);
      }
      for (var row = 1; row < p.rows; row++) {
        line(x, y + row * m.mh * scale, x + w, y + row * m.mh * scale, colorModule);
      }
      rect(x - gap, y - gap, w + gap * 2, h + gap * 2, colorFrame);
      for (final c in [
        [x, y, -gap, -gap],
        [x + w, y, gap, -gap],
        [x, y + h, -gap, gap],
        [x + w, y + h, gap, gap],
      ]) {
        line(c[0], c[1], c[0] + c[2], c[1] + c[3], colorFrame);
      }
      horizontal(x, x + m.mw * scale, y, y - 23, fmt(m.mw), 10);
      vertical(y, y + m.mh * scale, x, x - gap - 24, fmt(m.mh), true);
    }
    horizontal(x, x + w, y, 174, fmt(m.width));
    vertical(y, y + h, x + w, x + w + gap + 34, fmt(m.height));
    if (!steel || !m.embedded) {
      horizontal(x - gap, x + w + gap, y - gap, 140, fmt(m.outerWidth));
      vertical(y - gap, y + h + gap, x + w + gap, x + w + gap + 102, fmt(m.outerHeight));
    }
    text(
      x + w / 2,
      y + h + gap + 34,
      steel
          ? '竖管 ${m.verticalCount} 根 / 横管 ${p.htubes} 根 · ${fmt(p.tubeW)}×${fmt(p.tubeH)}mm'
          : '${p.cols} 列 × ${p.rows} 行 · 模组 ${fmt(m.mw)}×${fmt(m.mh)}mm',
      12,
      '#555555',
    );
  }

  final custom = p.preset == 'custom';
  text(sheetWidth / 2, 34,
      '整屏尺寸 ${fmt(m.width)}×${fmt(m.height)}mm${custom ? '' : '　 分辨率 ${m.resolution}'}　 理论用钢量 ${m.weight.toStringAsFixed(1)}kg', 14);
  text(sheetWidth / 2, 58,
      '结构管 ${m.tubeLength.toStringAsFixed(2)}m / ${m.tubeWeight.toStringAsFixed(1)}kg　 包边框 ${m.frameLength.toStringAsFixed(2)}m / ${m.frameWeight.toStringAsFixed(1)}kg　 ${m.embedded ? '内嵌式（无外框）' : '外框式'}', 12);
  final startX = 120 + gap;
  if (view == 'combined') {
    panel(startX, false);
    panel(startX + 780, true);
  } else {
    panel(startX, view == 'steel');
  }
  line(40, sheetHeight - 46, sheetWidth - 40, sheetHeight - 46, '#cccccc');
  text(42, sheetHeight - 24, 'LED 屏安装结构示意 · 单位：mm · 重量按理论管长估算，不含损耗与配件', 11, '#777777', 'start');
  text(sheetWidth - 42, sheetHeight - 24,
      view == 'combined' ? '模组排列 / 钢结构' : view == 'steel' ? '钢结构' : '模组排列', 11, '#777777', 'end');

  return DrawDoc(width: sheetWidth, height: sheetHeight, ops: ops, label: _viewLabel(view));
}
