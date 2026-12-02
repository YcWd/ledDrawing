import test from 'node:test';
import assert from 'node:assert/strict';
import { defaults, computeModel, presets, validate } from '../src/model.mjs';
import { renderDrawing } from '../src/drawing.mjs';

test('截图默认参数的尺寸及理论用钢量一致', () => {
  const m = computeModel(defaults);
  assert.equal(m.width, 1920);
  assert.equal(m.outerWidth, 2020);
  assert.equal(m.verticalCount, 11);
  assert.equal(m.bay, 192);
  assert.equal(m.resolution, '640×640');
  assert.equal(m.tubeWeight.toFixed(1), '22.7');
  assert.equal(m.frameWeight.toFixed(1), '18.8');
  assert.equal(m.weight.toFixed(1), '41.5');
});

test('竖装交换物理宽高和分辨率，不交换行列数', () => {
  const m = computeModel({ ...defaults, mw: 320, mh: 160, rx: 160, ry: 80, vertical: true, rows: 6 });
  assert.equal(m.width, 1600);
  assert.equal(m.height, 1920);
  assert.equal(m.resolution, '800×960');
});

test('小于50mm的包边不计外框钢重，50mm保留外框', () => {
  assert.equal(computeModel({ ...defaults, gap: 49.9 }).frameWeight, 0);
  assert.equal(computeModel({ ...defaults, gap: 0 }).embedded, true);
  assert.equal(computeModel({ ...defaults, gap: 50 }).embedded, false);
});

test('自定义管数与规格同时影响图纸和重量', () => {
  const m = computeModel({ ...defaults, vtubes: 1, htubes: 1, tubeW: 30, tubeH: 20, wt: 2 });
  assert.equal(m.verticalCount, 1);
  assert.equal(m.tubeLength, 3.84);
  assert.ok(Math.abs(m.tubeWeight - 3.84 * 2 * 2 * (30 + 20 - 4) * 0.00785) < 1e-10);
  for (const view of ['combined', 'modules', 'steel']) {
    const { svg } = renderDrawing(m, view);
    assert.ok(!/NaN|undefined|Infinity/.test(svg));
    assert.ok(svg.startsWith('<svg'));
    assert.ok(!svg.includes('http', svg.indexOf('xmlns=') + 40));
  }
});

test('所有预设均能生成合法尺寸的图纸', () => {
  for (const [index, [, , mw, mh, rx, ry]] of presets.entries()) {
    for (const vertical of [false, true]) {
      const m = computeModel({ ...defaults, preset: String(index), mw, mh, rx, ry, vertical });
      const { svg } = renderDrawing(m);
      assert.ok(!/NaN|undefined|Infinity/.test(svg));
    }
  }
});

test('拒绝小数行列、无效数值、非法壁厚与过密管材', () => {
  for (const invalid of [{ cols: 2.5 }, { rows: 0 }, { gap: -1 }, { mw: NaN }, { wt: 10 }, { vtubes: 200 }, { htubes: 200 }]) {
    assert.ok(validate({ ...defaults, ...invalid }));
  }
});

test('大包边图纸为底部图形和说明预留空间', () => {
  const m = computeModel({ ...defaults, cols: 1, rows: 1, gap: 2000 });
  const { height, svg } = renderDrawing(m);
  assert.ok(height > 800);
  assert.ok(!svg.includes('NaN'));
});
