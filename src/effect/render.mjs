import { drawScreenText, textArea } from './text-layout.mjs';
export { drawScreenText } from './text-layout.mjs';
import { surfacePoint, boundary } from './model.mjs';

const textures = new Map();

function polygon(ctx, points) {
  ctx.beginPath();
  points.forEach((p, i) => i ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y));
  ctx.closePath();
}

// 按填充方式缩放图片或视频，保持原始素材比例。
function fitMedia(ctx, media, width, height, fit, zoom) {
  const sw = media.videoWidth || media.naturalWidth || media.width;
  const sh = media.videoHeight || media.naturalHeight || media.height;
  if (!sw || !sh) return;
  if (fit === 'stretch') { ctx.drawImage(media, (1 - zoom) * width / 2, (1 - zoom) * height / 2, width * zoom, height * zoom); return; }
  const ratio = (fit === 'cover' ? Math.max(width / sw, height / sh) : Math.min(width / sw, height / sh)) * zoom;
  ctx.drawImage(media, (width - sw * ratio) / 2, (height - sh * ratio) / 2, sw * ratio, sh * ratio);
}

// 将素材三角形仿射映射到变形网格，图片、文字和视频共用同一渲染路径。
function triangle(ctx, texture, source, target) {
  const [a, b, c] = source, [p, q, r] = target;
  const det = (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y);
  if (Math.abs(det) < 0.0001) return;
  const A = ((q.x - p.x) * (c.y - a.y) - (r.x - p.x) * (b.y - a.y)) / det;
  const B = ((q.y - p.y) * (c.y - a.y) - (r.y - p.y) * (b.y - a.y)) / det;
  const C = ((r.x - p.x) * (b.x - a.x) - (q.x - p.x) * (c.x - a.x)) / det;
  const D = ((r.y - p.y) * (b.x - a.x) - (q.y - p.y) * (c.x - a.x)) / det;
  ctx.save();
  // 外扩极少量的裁剪边缘，消除相邻三角形的抗锯齿缝隙。
  const center = { x: (p.x + q.x + r.x) / 3, y: (p.y + q.y + r.y) / 3 };
  polygon(ctx, target.map(t => { const d = Math.hypot(t.x - center.x, t.y - center.y); return { x: t.x + (t.x - center.x) / d * 0.45, y: t.y + (t.y - center.y) / d * 0.45 }; }));
  ctx.clip();
  ctx.transform(A, B, C, D, p.x - A * a.x - C * a.y, p.y - B * a.x - D * a.y);
  ctx.drawImage(texture, 0, 0);
  ctx.restore();
}

// 生成屏内纹理；关闭跟随变形时这里只绘制底色，文字随后平面叠加。
function contentTexture(s, resources, time) {
  let texture = textures.get(s.id);
  if (!texture) { texture = document.createElement('canvas'); textures.set(s.id, texture); }
  const width = Math.max(64, Math.min(1920, Math.round(s.width)));
  const height = Math.max(32, Math.min(1080, Math.round(s.height)));
  if (texture.width !== width || texture.height !== height) { texture.width = width; texture.height = height; }
  const ctx = texture.getContext('2d');
  ctx.fillStyle = s.textBackground;
  ctx.fillRect(0, 0, width, height);
  const resource = resources.get(s.resource);
  if ((s.content === 'image' || s.content === 'video') && resource) fitMedia(ctx, resource.element, width, height, s.fit, s.contentZoom);
  if (s.content === 'text' && s.textFollowShape) drawScreenText(ctx, s, width, height, time);
  if (s.content === 'bars') {
    ['#ffffff', '#ffe636', '#36e5ed', '#4cde72', '#ef4bca', '#ed4856', '#3d61e9'].forEach((color, i) => { ctx.fillStyle = color; ctx.fillRect(i * width / 7, 0, width / 7 + 1, height); });
  }
  if ((s.content === 'image' || s.content === 'video') && !resource) {
    ctx.fillStyle = '#8eabc7'; ctx.textAlign = 'center'; ctx.font = '24px Microsoft YaHei'; ctx.fillText('请上传屏内素材', width / 2, height / 2);
  }
  return texture;
}

// 绘制带箭头的自定义标注或尺寸标注。
export function drawAnnotation(ctx, a, b, label, color, size) {
  ctx.save(); ctx.strokeStyle = color; ctx.fillStyle = color; ctx.lineWidth = 2;
  ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(b.x, b.y); ctx.stroke();
  const angle = Math.atan2(b.y - a.y, b.x - a.x);
  for (const [p, theta] of [[a, angle], [b, angle + Math.PI]]) {
    ctx.beginPath(); ctx.moveTo(p.x, p.y);
    ctx.lineTo(p.x + Math.cos(theta - 0.4) * 12, p.y + Math.sin(theta - 0.4) * 12);
    ctx.lineTo(p.x + Math.cos(theta + 0.4) * 12, p.y + Math.sin(theta + 0.4) * 12); ctx.closePath(); ctx.fill();
  }
  ctx.font = `${size}px Microsoft YaHei`; ctx.textAlign = 'center';
  ctx.lineWidth = 5; ctx.strokeStyle = '#101624';
  const x = (a.x + b.x) / 2, y = (a.y + b.y) / 2 - 12;
  ctx.strokeText(label, x, y); ctx.fillText(label, x, y); ctx.restore();
}

// 预览和导出共用场景合成，不将选择框与控制点写入导出图像。
export function renderScene(canvas, scene, resources, time = 0) {
  for (const id of textures.keys()) if (!scene.screens.some(s => s.id === id)) textures.delete(id);
  const ctx = canvas.getContext('2d');
  ctx.save(); ctx.scale(canvas.width / scene.width, canvas.height / scene.height);
  ctx.fillStyle = scene.backgroundColor; ctx.fillRect(0, 0, scene.width, scene.height);
  const bg = resources.get(scene.background);
  if (bg) {
    ctx.save(); ctx.filter = `brightness(${scene.backgroundBrightness})`;
    fitMedia(ctx, bg.element, scene.width, scene.height, scene.backgroundFit, scene.backgroundZoom); ctx.restore();
  }
  for (const s of scene.screens) {
    const points = boundary(s), texture = contentTexture(s, resources, time);
    ctx.save(); ctx.globalAlpha = s.opacity;
    polygon(ctx, points);
    if (s.shadow) { ctx.shadowColor = '#000000a0'; ctx.shadowBlur = 24; ctx.shadowOffsetY = 10; }
    ctx.fillStyle = s.borderColor; ctx.fill();
    ctx.shadowColor = 'transparent';
    ctx.lineWidth = s.border * 2; ctx.lineJoin = 'round'; ctx.strokeStyle = s.borderColor;
    if (s.border > 0) ctx.stroke();
    polygon(ctx, points); ctx.clip();
    ctx.filter = `brightness(${s.brightness})`;
    const flat = (s.shape === 'plane' || s.shape === 'free') && s.corners.every(point => point.every(value => value === 0)) && Object.keys(s.mesh).length === 0;
    if (flat) {
      ctx.save();
      ctx.translate(s.x + s.width / 2, s.y + s.height / 2);
      ctx.rotate(s.rotation * Math.PI / 180);
      ctx.drawImage(texture, -s.width / 2, -s.height / 2, s.width, s.height);
      ctx.restore();
    }
    const columns = flat ? 0 : Math.max(16, s.cols * 3), rows = Math.max(4, s.rows * 2);
    for (let row = 0; row < rows; row++) for (let col = 0; col < columns; col++) {
      const uv = [[col / columns, row / rows], [(col + 1) / columns, row / rows], [(col + 1) / columns, (row + 1) / rows], [col / columns, (row + 1) / rows]];
      const source = uv.map(([u, v]) => ({ x: u * texture.width, y: v * texture.height }));
      const target = uv.map(([u, v]) => surfacePoint(s, u, v));
      triangle(ctx, texture, [source[0], source[1], source[2]], [target[0], target[1], target[2]]);
      triangle(ctx, texture, [source[0], source[2], source[3]], [target[0], target[2], target[3]]);
    }
    if (s.content === 'text' && !s.textFollowShape) {
      const center = surfacePoint(s, 0.5, 0.5);
      ctx.save(); ctx.translate(center.x, center.y); ctx.rotate(s.rotation * Math.PI / 180);
      ctx.translate(-s.width / 2, -s.height / 2);
      drawScreenText(ctx, s, s.width, s.height, time, textArea(s));
      ctx.restore();
    }
    ctx.restore();
    if (s.dimensions) {
      const topLeft = surfacePoint(s, 0, 0), topRight = surfacePoint(s, 1, 0), bottomRight = surfacePoint(s, 1, 1);
      drawAnnotation(ctx, { x: topLeft.x, y: topLeft.y - 35 }, { x: topRight.x, y: topRight.y - 35 }, `${s.physicalWidth} mm`, s.annotationColor, s.annotationSize);
      drawAnnotation(ctx, { x: topRight.x + 40, y: topRight.y }, { x: bottomRight.x + 40, y: bottomRight.y }, `${s.physicalHeight} mm`, s.annotationColor, s.annotationSize);
    }
  }
  for (const a of scene.annotations) drawAnnotation(ctx, a.start, a.end, a.label, a.color, a.size);
  ctx.restore();
}

// 控制点仅绘制在透明的编辑覆盖层。
export function renderOverlay(canvas, scene, selected, mesh, draft) {
  const ctx = canvas.getContext('2d'); ctx.clearRect(0, 0, canvas.width, canvas.height);
  ctx.save(); ctx.scale(canvas.width / scene.width, canvas.height / scene.height);
  const s = scene.screens.find(item => item.id === selected);
  const handles = [];
  if (s) {
    polygon(ctx, boundary(s)); ctx.strokeStyle = '#5db7ff'; ctx.lineWidth = 2; ctx.stroke();
    if (mesh) {
      ctx.lineWidth = 1; ctx.strokeStyle = '#6fc5ffa0';
      for (let r = 0; r <= s.rows; r++) { ctx.beginPath(); for (let c = 0; c <= s.cols; c++) { const p = surfacePoint(s, c / s.cols, r / s.rows); c ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y); } ctx.stroke(); }
      for (let c = 0; c <= s.cols; c++) { ctx.beginPath(); for (let r = 0; r <= s.rows; r++) { const p = surfacePoint(s, c / s.cols, r / s.rows); r ? ctx.lineTo(p.x, p.y) : ctx.moveTo(p.x, p.y); } ctx.stroke(); }
      for (let r = 0; r <= s.rows; r++) for (let c = 0; c <= s.cols; c++) handles.push({ ...surfacePoint(s, c / s.cols, r / s.rows), key: `${c},${r}` });
    } else [[0, 0], [1, 0], [1, 1], [0, 1]].forEach(([u, v], index) => handles.push({ ...surfacePoint(s, u, v), index }));
    for (const p of handles) { ctx.beginPath(); ctx.arc(p.x, p.y, 7, 0, Math.PI * 2); ctx.fillStyle = '#4da6ff'; ctx.fill(); ctx.strokeStyle = '#fff'; ctx.stroke(); }
  }
  if (draft) drawAnnotation(ctx, draft.start, draft.end, draft.label, draft.color, draft.size);
  ctx.restore();
  return handles;
}
