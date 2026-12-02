export const presets = [
  ['P1.25 — 320×160mm', 1.25, 320, 160, 256, 128],
  ['P1.5 — 320×160mm', 1.5, 320, 160, 208, 104],
  ['P1.86 — 320×160mm', 1.86, 320, 160, 172, 86],
  ['P2.0 — 320×160mm', 2, 320, 160, 160, 80],
  ['P2.0 — 256×128mm', 2, 256, 128, 128, 64],
  ['P2.5 — 320×160mm', 2.5, 320, 160, 128, 64],
  ['P3.0 — 192×192mm', 3, 192, 192, 64, 64],
  ['P4.0 — 256×128mm', 4, 256, 128, 64, 32],
  ['P4.0 — 256×256mm', 4, 256, 256, 64, 64],
  ['P0.9 — 600×337.5mm（箱体）', 0.9, 600, 337.5, 640, 360],
  ['P1.25 — 600×337.5mm（箱体）', 1.25, 600, 337.5, 480, 270],
  ['P1.56 — 600×337.5mm（箱体）', 1.56, 600, 337.5, 384, 216],
  ['P1.8 — 600×337.5mm（箱体）', 1.8, 600, 337.5, 320, 180],
  ['P4.75 单双色 — 304×152mm', 4.75, 304, 152, 64, 32],
  ['租赁屏模组 — 250×250mm', 3.91, 250, 250, 64, 64],
  ['压铸铝箱体 — 640×480mm', 2.5, 640, 480, 256, 192],
];

export const defaults = {
  preset: '6', vertical: false, cols: 10, rows: 10, gap: 50,
  mw: 192, mh: 192, rx: 64, ry: 64,
  tubeW: 40, tubeH: 20, frameW: 50, frameH: 100,
  htubes: 2, vtubes: '', wt: 1, wtFrame: 1,
  moduleWatts: 15, supplyWatts: 200, voltage: 5, loadPercent: 80, modulesPerSupply: 6, powerGroupColumns: 3,
};

export const fmt = value => Number(value.toFixed(2)).toString();

// 校验输入，避免无效尺寸或管材参数进入绘图与重量计算。
export function validate(p) {
  for (const key of ['cols', 'rows', 'htubes']) {
    if (!Number.isInteger(p[key]) || p[key] < 1 || p[key] > 200) return '行数、列数和横管数应为 1–200 的整数。';
  }
  if (p.vtubes !== '' && (!Number.isInteger(p.vtubes) || p.vtubes < 1 || p.vtubes > 200)) return '竖管数应为 1–200 的整数，或留空自动计算。';
  for (const key of ['mw', 'mh', 'tubeW', 'tubeH', 'frameW', 'frameH', 'wt', 'wtFrame']) {
    if (!Number.isFinite(p[key]) || p[key] <= 0 || p[key] > 10000) return '尺寸与壁厚须大于 0，且不超过 10000mm。';
  }
  if (!Number.isFinite(p.gap) || p.gap < 0 || p.gap > 2000) return '包边尺寸应为 0–2000mm。';
  if (p.wt * 2 >= Math.min(p.tubeW, p.tubeH) || p.wtFrame * 2 >= Math.min(p.frameW, p.frameH)) return '壁厚必须小于对应管材短边的一半。';
  const width = p.cols * (p.vertical ? p.mh : p.mw);
  const height = p.rows * (p.vertical ? p.mw : p.mh);
  if (p.tubeW > Math.min(width, height)) return '内框管宽不能超过屏体宽或高。';
  const verticalCount = p.vtubes === '' ? p.cols + 1 : p.vtubes;
  if (verticalCount * p.tubeW > width || p.htubes * p.tubeW > height) return '管材排列过密，请减少管数或管宽。';
  if (p.gap >= 50 && p.frameW * 2 > Math.min(width + 2 * p.gap, height + 2 * p.gap)) return '外框管宽超过包框可用尺寸。';
  return '';
}

// 根据安装方向与管材规格计算整屏尺寸及理论用钢量。
export function computeModel(p) {
  const error = validate(p);
  if (error) throw new Error(error);
  const mw = p.vertical ? p.mh : p.mw;
  const mh = p.vertical ? p.mw : p.mh;
  const width = p.cols * mw, height = p.rows * mh;
  const outerWidth = width + 2 * p.gap, outerHeight = height + 2 * p.gap;
  const verticalCount = p.vtubes === '' ? p.cols + 1 : p.vtubes;
  const embedded = p.gap < 50;
  const kgPerM = (a, b, t) => 2 * t * (a + b - 2 * t) * 0.00785;
  const tubeLength = (verticalCount * height + p.htubes * width) / 1000;
  const frameLength = embedded ? 0 : 2 * (outerWidth + outerHeight) / 1000;
  const tubeWeight = tubeLength * kgPerM(p.tubeW, p.tubeH, p.wt);
  const frameWeight = frameLength * kgPerM(p.frameW, p.frameH, p.wtFrame);
  return {
    params: { ...p }, mw, mh, width, height, outerWidth, outerHeight,
    verticalCount, embedded, bay: verticalCount > 1 ? width / (verticalCount - 1) : width,
    tubeLength, frameLength, tubeWeight, frameWeight, weight: tubeWeight + frameWeight,
    resolution: `${p.cols * (p.vertical ? p.ry : p.rx)}×${p.rows * (p.vertical ? p.rx : p.ry)}`,
  };
}
