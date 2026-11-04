import { boundary, surfacePoint } from './model.mjs';

const areaCache = new WeakMap();

// 在变形后的轮廓内寻找完整矩形区域，供不跟随变形的平面文字使用。
export function textArea(s) {
  const key = JSON.stringify([s.width, s.height, s.shape, s.bend, s.corners, s.cols, s.rows, s.mesh]);
  const cached = areaCache.get(s);
  if (cached?.key === key) return cached.area;
  const center = surfacePoint(s, 0.5, 0.5), angle = -s.rotation * Math.PI / 180;
  const points = boundary(s).map(p => {
    const dx = p.x - center.x, dy = p.y - center.y;
    return { x: dx * Math.cos(angle) - dy * Math.sin(angle) + s.width / 2, y: dx * Math.sin(angle) + dy * Math.cos(angle) + s.height / 2 };
  });
  const x = Math.min(...points.map(p => p.x)), y = Math.min(...points.map(p => p.y));
  const width = Math.max(...points.map(p => p.x)) - x, height = Math.max(...points.map(p => p.y)) - y;
  if (width <= 0 || height <= 0) return { x, y, width: 0, height: 0 };
  const size = 128, mask = document.createElement('canvas');
  mask.width = size; mask.height = size;
  const ctx = mask.getContext('2d');
  ctx.beginPath();
  points.forEach((p, index) => {
    const px = (p.x - x) / width * size, py = (p.y - y) / height * size;
    index ? ctx.lineTo(px, py) : ctx.moveTo(px, py);
  });
  ctx.closePath(); ctx.fill();
  const pixels = ctx.getImageData(0, 0, size, size).data;
  const opaque = (col, row) => pixels[(row * size + col) * 4 + 3] === 255;
  const heights = Array(size).fill(0);
  let best = { x: 0, y: 0, width: 0, height: 0 };
  for (let row = 1; row < size - 1; row++) {
    for (let col = 1; col < size - 1; col++) {
      // 向轮廓内部留一格安全边距，避免抗锯齿边缘削掉笔画。
      const inside = opaque(col, row) && opaque(col - 1, row) && opaque(col + 1, row) && opaque(col, row - 1) && opaque(col, row + 1);
      heights[col] = inside ? heights[col] + 1 : 0;
    }
    const stack = [];
    for (let col = 0; col <= size; col++) {
      const current = col === size ? 0 : heights[col];
      let start = col;
      while (stack.length && stack.at(-1).height > current) {
        const item = stack.pop(); start = item.start;
        const candidateWidth = col - item.start;
        if (candidateWidth * item.height > best.width * best.height) best = { x: item.start, y: row - item.height + 1, width: candidateWidth, height: item.height };
      }
      if (current > 0 && (!stack.length || stack.at(-1).height < current)) stack.push({ start, height: current });
    }
  }
  const area = { x: x + best.x / size * width, y: y + best.y / size * height, width: best.width / size * width, height: best.height / size * height };
  areaCache.set(s, { key, area });
  return area;
}

// 按实际笔画边界计算文字块，整体缩小以适配可用区域，保留对齐与滚动设置。
export function drawScreenText(ctx, s, width, height, time, area = { x: 0, y: 0, width, height }) {
  if (!s.text.trim() || area.width <= 0 || area.height <= 0) return;
  const fontSize = height * s.fontSizePercent / 100;
  const padding = Math.min(area.width, area.height) * 0.04 + 0.5;
  const innerWidth = Math.max(0, area.width - 2 * padding), innerHeight = Math.max(0, area.height - 2 * padding);
  if (!innerWidth || !innerHeight) return;
  ctx.save();
  ctx.font = `bold ${fontSize}px "Microsoft YaHei", sans-serif`;
  ctx.textAlign = 'left'; ctx.textBaseline = 'alphabetic'; ctx.fillStyle = s.textColor;
  const lines = s.text.split('\n'), metrics = lines.map(line => ctx.measureText(line));
  const ascent = Math.max(...metrics.map(m => m.actualBoundingBoxAscent));
  const descent = Math.max(...metrics.map(m => m.actualBoundingBoxDescent));
  const lineHeight = Math.max(fontSize * 1.25, ascent + descent);
  const lineWidth = Math.max(...metrics.map(m => m.width));
  const blockWidth = s.textAlign === 'justify' ? Math.max(lineWidth, innerWidth / s.contentZoom) : lineWidth;
  const runs = [];
  let left = 0, right = blockWidth, top = 0, bottom = (lines.length - 1) * lineHeight + ascent + descent;
  lines.forEach((line, index) => {
    const baseline = ascent + index * lineHeight;
    let x = s.textAlign === 'right' ? blockWidth - metrics[index].width : s.textAlign === 'center' ? (blockWidth - metrics[index].width) / 2 : 0;
    const chars = Array.from(line), justified = s.textAlign === 'justify' && chars.length > 1;
    const pieces = justified ? chars : [line];
    const widths = pieces.map(piece => ctx.measureText(piece));
    const gap = justified ? Math.max(0, (blockWidth - widths.reduce((sum, m) => sum + m.width, 0)) / (pieces.length - 1)) : 0;
    pieces.forEach((piece, i) => {
      const m = widths[i];
      runs.push({ text: piece, x, y: baseline });
      left = Math.min(left, x - m.actualBoundingBoxLeft); right = Math.max(right, x + m.actualBoundingBoxRight);
      top = Math.min(top, baseline - m.actualBoundingBoxAscent); bottom = Math.max(bottom, baseline + m.actualBoundingBoxDescent);
      x += m.width + gap;
    });
  });
  const inkWidth = right - left, inkHeight = bottom - top;
  const angle = s.textAngle * Math.PI / 180;
  const rotatedWidth = Math.abs(Math.cos(angle)) * inkWidth + Math.abs(Math.sin(angle)) * inkHeight;
  const rotatedHeight = Math.abs(Math.sin(angle)) * inkWidth + Math.abs(Math.cos(angle)) * inkHeight;
  const zoom = s.contentZoom;
  const fit = Math.min(1, innerWidth / (rotatedWidth * zoom), innerHeight / (rotatedHeight * zoom));
  const scale = fit * zoom, scaledWidth = rotatedWidth * scale, scaledHeight = rotatedHeight * scale;
  const cx = s.textAlign === 'left' || s.textAlign === 'justify' ? area.x + padding + scaledWidth / 2 : s.textAlign === 'right' ? area.x + area.width - padding - scaledWidth / 2 : area.x + area.width / 2;
  const cy = s.textVerticalAlign === 'top' ? area.y + padding + scaledHeight / 2 : s.textVerticalAlign === 'bottom' ? area.y + area.height - padding - scaledHeight / 2 : area.y + area.height / 2;
  ctx.translate(cx, cy); ctx.rotate(angle); ctx.scale(scale, scale); ctx.translate(-(left + right) / 2, -(top + bottom) / 2);
  const scrolling = s.textScroll !== 'fixed' && s.textSpeed > 0;
  const span = Math.max(inkWidth, innerWidth / scale) + Math.max(40, fontSize);
  const phase = scrolling ? time * s.textSpeed % (span * scale) / scale * (s.textScroll === 'forward' ? -1 : 1) : 0;
  for (const copy of scrolling ? [-2, -1, 0, 1, 2] : [0]) {
    for (const run of runs) ctx.fillText(run.text, run.x + phase + copy * span, run.y);
  }
  ctx.restore();
}
