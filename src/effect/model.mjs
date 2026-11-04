export const shapeNames = { plane: '平面', curve: '弧形', fold: '折角', cylinder: '圆柱', free: '自由形状' };

// 创建屏体的独立配置，素材通过资源编号关联。
export function createScreen(id) {
  return {
    id, name: `屏体 ${id}`, x: 410 + (id - 1) * 50, y: 340 + (id - 1) * 35, width: 1050, height: 340,
    rotation: 0, shape: 'plane', bend: 0.4, cols: 4, rows: 2,
    corners: [[0, 0], [0, 0], [0, 0], [0, 0]], mesh: {},
    content: 'text', resource: null, text: '欢迎光临', textColor: '#ff3b3b', fontSizePercent: 28,
    textAlign: 'center', textVerticalAlign: 'middle', textScroll: 'fixed', textAngle: 0, textFollowShape: true,
    textBackground: '#050505', textSpeed: 60, fit: 'cover', contentZoom: 1,
    opacity: 1, brightness: 1, border: 12, borderColor: '#141a24', shadow: true,
    dimensions: false, physicalWidth: 3000, physicalHeight: 1000,
    annotationColor: '#ff5f5f', annotationSize: 24,
  };
}

export function createScene() {
  return { width: 1920, height: 1080, background: null, backgroundColor: '#253248', backgroundFit: 'cover', backgroundZoom: 1, backgroundBrightness: 1, screens: [createScreen(1)], annotations: [] };
}

// 计算屏幕曲面、四角透视和局部网格变形后的画布坐标。
export function surfacePoint(s, u, v) {
  let x = u, y = v;
  if (s.shape === 'curve') y += s.bend * (1 - (2 * u - 1) ** 2) * 0.35;
  if (s.shape === 'fold') y += Math.abs(2 * u - 1) * s.bend * 0.45;
  if (s.shape === 'cylinder') {
    const angle = (u - 0.5) * Math.PI * (0.25 + s.bend * 0.65);
    const edge = Math.PI * (0.25 + s.bend * 0.65) / 2;
    x = 0.5 + Math.sin(angle) / Math.sin(edge) / 2;
    y = 0.5 + (v - 0.5) * (0.6 + 0.4 * Math.cos(angle));
  }
  const weights = [(1 - u) * (1 - v), u * (1 - v), u * v, (1 - u) * v];
  s.corners.forEach(([dx, dy], i) => { x += dx * weights[i]; y += dy * weights[i]; });
  const col = Math.min(s.cols - 1, Math.floor(u * s.cols));
  const row = Math.min(s.rows - 1, Math.floor(v * s.rows));
  const tx = u * s.cols - col, ty = v * s.rows - row;
  for (const [dc, dr, weight] of [[0, 0, (1 - tx) * (1 - ty)], [1, 0, tx * (1 - ty)], [1, 1, tx * ty], [0, 1, (1 - tx) * ty]]) {
    const offset = s.mesh[`${col + dc},${row + dr}`];
    if (offset) { x += offset[0] * weight; y += offset[1] * weight; }
  }
  const radians = s.rotation * Math.PI / 180;
  const dx = (x - 0.5) * s.width, dy = (y - 0.5) * s.height;
  return { x: s.x + s.width / 2 + dx * Math.cos(radians) - dy * Math.sin(radians), y: s.y + s.height / 2 + dx * Math.sin(radians) + dy * Math.cos(radians) };
}

// 屏幕轮廓与点击命中共用曲面边界。
export function boundary(s) {
  const points = [];
  for (let i = 0; i <= 24; i++) points.push(surfacePoint(s, i / 24, 0));
  for (let i = 1; i <= 12; i++) points.push(surfacePoint(s, 1, i / 12));
  for (let i = 23; i >= 0; i--) points.push(surfacePoint(s, i / 24, 1));
  for (let i = 11; i > 0; i--) points.push(surfacePoint(s, 0, i / 12));
  return points;
}

export function contains(points, point) {
  let inside = false;
  for (let i = 0, j = points.length - 1; i < points.length; j = i++) {
    const a = points[i], b = points[j];
    if ((a.y > point.y) !== (b.y > point.y) && point.x < (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x) inside = !inside;
  }
  return inside;
}

// 对拖动位移作反向旋转，保存为屏体局部坐标。
export function localDelta(s, dx, dy) {
  const angle = -s.rotation * Math.PI / 180;
  return [(dx * Math.cos(angle) - dy * Math.sin(angle)) / s.width, (dx * Math.sin(angle) + dy * Math.cos(angle)) / s.height];
}
