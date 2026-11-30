// 参数校验与理论用钢量计算。与 Electron 版 src/model.mjs 保持同一口径。

class Preset {
  final String label;
  final double pitch;
  final double width;
  final double height;
  final int rx;
  final int ry;
  const Preset(this.label, this.pitch, this.width, this.height, this.rx, this.ry);
}

const List<Preset> presets = [
  Preset('P1.25 — 320×160mm', 1.25, 320, 160, 256, 128),
  Preset('P1.5 — 320×160mm', 1.5, 320, 160, 208, 104),
  Preset('P1.86 — 320×160mm', 1.86, 320, 160, 172, 86),
  Preset('P2.0 — 320×160mm', 2, 320, 160, 160, 80),
  Preset('P2.0 — 256×128mm', 2, 256, 128, 128, 64),
  Preset('P2.5 — 320×160mm', 2.5, 320, 160, 128, 64),
  Preset('P3.0 — 192×192mm', 3, 192, 192, 64, 64),
  Preset('P4.0 — 256×128mm', 4, 256, 128, 64, 32),
  Preset('P4.0 — 256×256mm', 4, 256, 256, 64, 64),
  Preset('P0.9 — 600×337.5mm（箱体）', 0.9, 600, 337.5, 640, 360),
  Preset('P1.25 — 600×337.5mm（箱体）', 1.25, 600, 337.5, 480, 270),
  Preset('P1.56 — 600×337.5mm（箱体）', 1.56, 600, 337.5, 384, 216),
  Preset('P1.8 — 600×337.5mm（箱体）', 1.8, 600, 337.5, 320, 180),
  Preset('P4.75 单双色 — 304×152mm', 4.75, 304, 152, 64, 32),
  Preset('租赁屏模组 — 250×250mm', 3.91, 250, 250, 64, 64),
  Preset('压铸铝箱体 — 640×480mm', 2.5, 640, 480, 256, 192),
];

class DrawParams {
  String preset;
  bool vertical;
  int cols;
  int rows;
  double gap;
  double mw;
  double mh;
  double tubeW;
  double tubeH;
  double frameW;
  double frameH;
  int htubes;
  int? vtubes; // null 表示自动（列数 + 1）
  double wt;
  double wtFrame;
  double moduleWatts;
  double supplyWatts;
  double voltage;
  double loadPercent;
  int modulesPerSupply;
  int powerGroupColumns;

  DrawParams({
    this.preset = '2',
    this.vertical = false,
    this.cols = 22,
    this.rows = 24,
    this.gap = 50,
    this.mw = 320,
    this.mh = 160,
    this.tubeW = 40,
    this.tubeH = 20,
    this.frameW = 50,
    this.frameH = 100,
    this.htubes = 2,
    this.vtubes,
    this.wt = 1,
    this.wtFrame = 1,
    this.moduleWatts = 15,
    this.supplyWatts = 200,
    this.voltage = 5,
    this.loadPercent = 80,
    this.modulesPerSupply = 6,
    this.powerGroupColumns = 3,
  });

  DrawParams copy() => DrawParams(
        preset: preset,
        vertical: vertical,
        cols: cols,
        rows: rows,
        gap: gap,
        mw: mw,
        mh: mh,
        tubeW: tubeW,
        tubeH: tubeH,
        frameW: frameW,
        frameH: frameH,
        htubes: htubes,
        vtubes: vtubes,
        wt: wt,
        wtFrame: wtFrame,
        moduleWatts: moduleWatts,
        supplyWatts: supplyWatts,
        voltage: voltage,
        loadPercent: loadPercent,
        modulesPerSupply: modulesPerSupply,
        powerGroupColumns: powerGroupColumns,
      );

}

String fmt(num value) => value.toDouble().toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');

String validate(DrawParams p) {
  for (final key in [p.cols, p.rows, p.htubes]) {
    if (key < 1 || key > 200) return '行数、列数和横管数应为 1–200 的整数。';
  }
  if (p.vtubes != null && (p.vtubes! < 1 || p.vtubes! > 200)) {
    return '竖管数应为 1–200 的整数，或留空自动计算。';
  }
  for (final key in [p.mw, p.mh, p.tubeW, p.tubeH, p.frameW, p.frameH, p.wt, p.wtFrame]) {
    if (!key.isFinite || key <= 0 || key > 10000) return '尺寸与壁厚须大于 0，且不超过 10000mm。';
  }
  if (!p.gap.isFinite || p.gap < 0 || p.gap > 2000) return '包边尺寸应为 0–2000mm。';
  if (p.wt * 2 >= (p.tubeW < p.tubeH ? p.tubeW : p.tubeH) ||
      p.wtFrame * 2 >= (p.frameW < p.frameH ? p.frameW : p.frameH)) {
    return '壁厚必须小于对应管材短边的一半。';
  }
  final width = p.cols * (p.vertical ? p.mh : p.mw);
  final height = p.rows * (p.vertical ? p.mw : p.mh);
  if (p.tubeW > (width < height ? width : height)) return '内框管宽不能超过屏体宽或高。';
  final verticalCount = p.vtubes ?? p.cols + 1;
  if (verticalCount * p.tubeW > width || p.htubes * p.tubeW > height) {
    return '管材排列过密，请减少管数或管宽。';
  }
  if (p.gap >= 50 &&
      p.frameW * 2 > (width + 2 * p.gap < height + 2 * p.gap ? width + 2 * p.gap : height + 2 * p.gap)) {
    return '外框管宽超过包框可用尺寸。';
  }
  return '';
}

class DrawModel {
  final DrawParams params;
  final double mw;
  final double mh;
  final double width;
  final double height;
  final double outerWidth;
  final double outerHeight;
  final int verticalCount;
  final bool embedded;
  final double bay;
  final double tubeLength;
  final double frameLength;
  final double tubeWeight;
  final double frameWeight;
  final double weight;
  final String resolution;

  DrawModel({
    required this.params,
    required this.mw,
    required this.mh,
    required this.width,
    required this.height,
    required this.outerWidth,
    required this.outerHeight,
    required this.verticalCount,
    required this.embedded,
    required this.bay,
    required this.tubeLength,
    required this.frameLength,
    required this.tubeWeight,
    required this.frameWeight,
    required this.weight,
    required this.resolution,
  });
}

double kgPerM(double a, double b, double t) => 2 * t * (a + b - 2 * t) * 0.00785;

DrawModel computeModel(DrawParams p) {
  final error = validate(p);
  if (error.isNotEmpty) throw FormatException(error);
  final mw = p.vertical ? p.mh : p.mw;
  final mh = p.vertical ? p.mw : p.mh;
  final width = p.cols * mw, height = p.rows * mh;
  final outerWidth = width + 2 * p.gap, outerHeight = height + 2 * p.gap;
  final verticalCount = p.vtubes ?? p.cols + 1;
  final embedded = p.gap < 50;
  final tubeLength = (verticalCount * height + p.htubes * width) / 1000;
  final frameLength = embedded ? 0.0 : 2 * (outerWidth + outerHeight) / 1000;
  final tubeWeight = tubeLength * kgPerM(p.tubeW, p.tubeH, p.wt);
  final frameWeight = frameLength * kgPerM(p.frameW, p.frameH, p.wtFrame);
  final selected = p.preset == 'custom' ? null : presets[int.tryParse(p.preset) ?? -1];
  final rx = selected?.rx ?? 0, ry = selected?.ry ?? 0;
  return DrawModel(
    params: p.copy(),
    mw: mw,
    mh: mh,
    width: width,
    height: height,
    outerWidth: outerWidth,
    outerHeight: outerHeight,
    verticalCount: verticalCount,
    embedded: embedded,
    bay: verticalCount > 1 ? width / (verticalCount - 1) : width,
    tubeLength: tubeLength,
    frameLength: frameLength,
    tubeWeight: tubeWeight,
    frameWeight: frameWeight,
    weight: tubeWeight + frameWeight,
    resolution: '${p.cols * (p.vertical ? ry : rx)}×${p.rows * (p.vertical ? rx : ry)}',
  );
}
