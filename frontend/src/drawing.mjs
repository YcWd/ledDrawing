import { fmt } from './model.mjs';

const colors = { module: '#cc2222', frame: '#666666', steel: '#333333', dim: '#228822' };

// 使用真实尺寸比例绘制模组排列、钢结构与标注，生成独立 SVG 图片。
export function renderDrawing(model, view = 'combined') {
  const m = model, p = m.params;
  const scale = 500 / Math.max(m.outerWidth, m.outerHeight);
  const w = m.width * scale, h = m.height * scale, gap = p.gap * scale;
  const sheetWidth = view === 'combined' ? 1600 : 820;
  const sheetHeight = Math.max(540, h + 2 * gap + 330);
  const parts = [];
  const line = (x1, y1, x2, y2, color = colors.dim, dash = '') => {
    parts.push(`<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${color}" stroke-width="0.9" ${dash ? 'stroke-dasharray="5 4"' : ''}/>`);
  };
  const rect = (x, y, width, height, color) => parts.push(`<rect x="${x}" y="${y}" width="${width}" height="${height}" fill="none" stroke="${color}" stroke-width="1.1"/>`);
  const text = (x, y, value, size = 12, color = colors.dim, anchor = 'middle') => {
    parts.push(`<text x="${x}" y="${y}" font-size="${size}" fill="${color}" text-anchor="${anchor}">${value}</text>`);
  };

  // 尺寸线含延伸线、内向箭头和数值。
  function horizontal(x1, x2, edge, y, value, size = 13) {
    line(x1, edge, x1, y - 5); line(x2, edge, x2, y - 5);
    parts.push(`<path d="M ${x1},${y} H ${x2}" fill="none" stroke="${colors.dim}" stroke-width="0.9" marker-start="url(#arrow)" marker-end="url(#arrow)"/>`);
    text((x1 + x2) / 2, y - 8, value, size);
  }
  function vertical(y1, y2, edge, x, value, left = false) {
    line(edge, y1, x + (left ? -5 : 5), y1); line(edge, y2, x + (left ? -5 : 5), y2);
    parts.push(`<path d="M ${x},${y1} V ${y2}" fill="none" stroke="${colors.dim}" stroke-width="0.9" marker-start="url(#arrow)" marker-end="url(#arrow)"/>`);
    text(x + (left ? -9 : 9), (y1 + y2) / 2 + 4, value, 12, colors.dim, left ? 'end' : 'start');
  }

  // 两个视图共享尺寸基准，管宽和数量直接来自当前参数。
  function panel(x, steel) {
    const y = 210 + gap;
    const title = steel ? 'LED 钢结构示意图' : 'LED 模组排列图';
    text(x + w / 2, 112, `${title}${p.vertical ? '（竖装）' : ''}`, 17, steel ? colors.steel : colors.module);
    if (steel) {
      const tube = p.tubeW * scale;
      for (let i = 0; i < p.htubes; i++) {
        const ty = p.htubes === 1 ? (h - tube) / 2 : i * (h - tube) / (p.htubes - 1);
        rect(x, y + ty, w, tube, colors.steel);
      }
      for (let i = 0; i < m.verticalCount; i++) {
        const tx = m.verticalCount === 1 ? (w - tube) / 2 : i * (w - tube) / (m.verticalCount - 1);
        rect(x + tx, y, tube, h, colors.steel);
        line(x + tx + tube / 2, y, x + tx + tube / 2, y + h, '#aa7711', true);
      }
      if (!m.embedded) {
        const fw = p.frameW * scale;
        rect(x - gap, y - gap, w + gap * 2, fw, colors.module);
        rect(x - gap, y + h + gap - fw, w + gap * 2, fw, colors.module);
        rect(x - gap, y - gap, fw, h + gap * 2, colors.module);
        rect(x + w + gap - fw, y - gap, fw, h + gap * 2, colors.module);
      }
      if (m.verticalCount > 1) {
        const bayWidth = w / (m.verticalCount - 1);
        // 密集排列仅标注首末跨，避免文字重叠。
        const indices = bayWidth < 35 ? [...new Set([0, m.verticalCount - 2])] : Array.from({ length: m.verticalCount - 1 }, (_, i) => i);
        for (const i of indices) horizontal(x + bayWidth * i, x + bayWidth * (i + 1), y, y - 19, fmt(m.bay), 10);
      }
    } else {
      rect(x, y, w, h, colors.module);
      for (let col = 1; col < p.cols; col++) line(x + col * m.mw * scale, y, x + col * m.mw * scale, y + h, colors.module);
      for (let row = 1; row < p.rows; row++) line(x, y + row * m.mh * scale, x + w, y + row * m.mh * scale, colors.module);
      rect(x - gap, y - gap, w + gap * 2, h + gap * 2, colors.frame);
      for (const [cx, cy, dx, dy] of [[x, y, -gap, -gap], [x + w, y, gap, -gap], [x, y + h, -gap, gap], [x + w, y + h, gap, gap]]) line(cx, cy, cx + dx, cy + dy, colors.frame);
      horizontal(x, x + m.mw * scale, y, y - 23, fmt(m.mw), 10);
      vertical(y, y + m.mh * scale, x, x - gap - 24, fmt(m.mh), true);
    }
    horizontal(x, x + w, y, 174, fmt(m.width));
    vertical(y, y + h, x + w, x + w + gap + 34, fmt(m.height));
    if (!steel || !m.embedded) {
      horizontal(x - gap, x + w + gap, y - gap, 140, fmt(m.outerWidth));
      vertical(y - gap, y + h + gap, x + w + gap, x + w + gap + 102, fmt(m.outerHeight));
    }
    text(x + w / 2, y + h + gap + 34, steel ? `竖管 ${m.verticalCount} 根 / 横管 ${p.htubes} 根 · ${fmt(p.tubeW)}×${fmt(p.tubeH)}mm` : `${p.cols} 列 × ${p.rows} 行 · 模组 ${fmt(m.mw)}×${fmt(m.mh)}mm`, 12, '#555555');
  }

  const custom = p.preset === 'custom';
  text(sheetWidth / 2, 34, `整屏尺寸 ${fmt(m.width)}×${fmt(m.height)}mm${custom ? '' : `　 分辨率 ${m.resolution}`}　 理论用钢量 ${m.weight.toFixed(1)}kg`, 14);
  text(sheetWidth / 2, 58, `结构管 ${m.tubeLength.toFixed(2)}m / ${m.tubeWeight.toFixed(1)}kg　 包边框 ${m.frameLength.toFixed(2)}m / ${m.frameWeight.toFixed(1)}kg　 ${m.embedded ? '内嵌式（无外框）' : '外框式'}`, 12);
  const startX = 120 + gap;
  if (view === 'combined') { panel(startX, false); panel(startX + 780, true); }
  else panel(startX, view === 'steel');
  line(40, sheetHeight - 46, sheetWidth - 40, sheetHeight - 46, '#cccccc');
  text(42, sheetHeight - 24, 'LED 屏安装结构示意 · 单位：mm · 重量按理论管长估算，不含损耗与配件', 11, '#777777', 'start');
  text(sheetWidth - 42, sheetHeight - 24, view === 'combined' ? '模组排列 / 钢结构' : view === 'steel' ? '钢结构' : '模组排列', 11, '#777777', 'end');
  return {
    width: sheetWidth, height: sheetHeight,
    svg: `<svg xmlns="http://www.w3.org/2000/svg" width="${sheetWidth}" height="${sheetHeight}" viewBox="0 0 ${sheetWidth} ${sheetHeight}" role="img" aria-label="LED 屏结构工程示意图"><title>LED 屏结构工程示意图</title><defs><marker id="arrow" viewBox="0 0 8 8" refX="1" refY="4" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M 8 0 L 0 4 L 8 8 Z" fill="${colors.dim}"/></marker></defs><rect width="100%" height="100%" fill="white"/><g font-family="Microsoft YaHei, SimSun, sans-serif">${parts.join('')}</g></svg>`,
  };
}
