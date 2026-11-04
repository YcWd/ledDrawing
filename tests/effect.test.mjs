import test from 'node:test';
import assert from 'node:assert/strict';
import { createScreen, surfacePoint, boundary, contains, localDelta } from '../src/effect/model.mjs';

test('平面坐标、旋转与局部拖动位移保持一致', () => {
  const s = createScreen(1);
  assert.deepEqual(surfacePoint(s, 0, 0), { x: s.x, y: s.y });
  assert.deepEqual(surfacePoint(s, 1, 1), { x: s.x + s.width, y: s.y + s.height });
  s.rotation = 90;
  const [dx, dy] = localDelta(s, 0, 105);
  assert.ok(Math.abs(dx - 0.1) < 1e-10);
  assert.ok(Math.abs(dy) < 1e-10);
});

test('四角调整以双线性插值影响整个屏体，网格仅影响相邻区域', () => {
  const s = createScreen(1);
  s.corners[0] = [0.2, 0.1];
  assert.equal(surfacePoint(s, 0, 0).x, s.x + s.width * 0.2);
  assert.equal(surfacePoint(s, 1, 1).x, s.x + s.width);
  const before = surfacePoint(s, 0.5, 0.5);
  s.mesh['2,1'] = [0.1, 0.2];
  assert.ok(Math.abs(surfacePoint(s, 0.5, 0.5).x - before.x - s.width * 0.1) < 1e-8);
});

test('所有形状可命中屏体内部并生成有限坐标', () => {
  for (const shape of ['plane', 'curve', 'fold', 'cylinder', 'free']) {
    const s = createScreen(1); s.shape = shape;
    const points = boundary(s);
    assert.ok(points.every(p => Number.isFinite(p.x) && Number.isFinite(p.y)));
    assert.ok(contains(points, surfacePoint(s, 0.5, 0.5)));
    assert.equal(contains(points, { x: -9999, y: -9999 }), false);
  }
});
