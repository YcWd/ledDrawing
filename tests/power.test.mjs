import test from 'node:test';
import assert from 'node:assert/strict';
import { defaults, computeModel } from '../src/model.mjs';
import { computePower, renderPower, powerBranches, layoutPowerGroup } from '../src/power.mjs';

test('6 modules form 3 columns by 2 rows without duplication', () => {
  const m = computeModel({ ...defaults, cols: 6, rows: 4 });
  const info = computePower(m);
  assert.equal(info.groups.length, 4);
  assert.deepEqual(info.groups[0], [0, 1, 2, 8, 7, 6]);
  assert.ok(info.groups.every(group => group.length === 6));
  assert.deepEqual(info.groups.flat().sort((a, b) => a - b), Array.from({ length: 24 }, (_, i) => i));
});

test('capacity, adjacency, three-column span and complete coverage across layouts', () => {
  for (const cols of [1, 2, 3, 7, 22]) for (const rows of [1, 5, 24]) for (const capacity of [1, 5, 6, 8, 32]) for (const maxCols of [1, 2, 3]) {
    const m = computeModel({ ...defaults, cols, rows, modulesPerSupply: capacity, powerGroupColumns: maxCols, supplyWatts: 1000 });
    const info = computePower(m);
    assert.deepEqual(info.groups.flat().sort((a, b) => a - b), Array.from({ length: cols * rows }, (_, i) => i));
    for (const group of info.groups) {
      assert.ok(group.length <= info.capacity);
      const columns = group.map(module => module % cols);
      assert.ok(Math.max(...columns) - Math.min(...columns) + 1 <= maxCols);
      for (let i = 1; i < group.length; i++) {
        const a = group[i - 1], b = group[i];
        assert.equal(Math.abs(a % cols - b % cols) + Math.abs(Math.floor(a / cols) - Math.floor(b / cols)), 1);
      }
      assert.deepEqual(powerBranches(group, cols).flatMap(branch => branch.modules).sort((a, b) => a - b), [...group].sort((a, b) => a - b));
    }
  }
});

test('power limit reduces capacity and region remainders use independent supplies', () => {
  const m = computeModel({ ...defaults, cols: 5, rows: 3, modulesPerSupply: 6, moduleWatts: 60 });
  const info = computePower(m);
  assert.equal(info.capacity, 2);
  assert.ok(info.groups.every(group => group.length * 60 <= 200 * 0.8));
  assert.equal(info.groups.filter(group => group.length === 1).length, 1);
  assert.throws(() => computePower(computeModel({ ...defaults, moduleWatts: 1000 })));
  assert.throws(() => computePower(computeModel({ ...defaults, powerGroupColumns: 4 })));
});

test('one-column setting preserves 88 supplies and three pairs for the reference', () => {
  const m = computeModel({ ...defaults, cols: 22, rows: 24, mw: 320, mh: 160, powerGroupColumns: 1 });
  const info = computePower(m);
  assert.equal(info.groups.length, 88);
  assert.equal(info.ratedWatts, 17600);
  assert.deepEqual(powerBranches(info.groups[0], 22), [
    { side: 'upper', modules: [0, 22] }, { side: 'left', modules: [44, 66] }, { side: 'right', modules: [88, 110] },
  ]);
});

test('module size changes routes but does not scale power symbols', () => {
  const a = computeModel({ ...defaults, cols: 6, rows: 4, mw: 320, mh: 160 });
  const b = computeModel({ ...defaults, cols: 6, rows: 4, mw: 640, mh: 320 });
  const group = computePower(a).groups[0];
  const x = layoutPowerGroup(a, group), y = layoutPowerGroup(b, group);
  assert.equal(x.pw, y.pw); assert.equal(x.ph, y.ph);
  assert.notDeepEqual(x.branches.map(branch => branch.paths), y.branches.map(branch => branch.paths));
  assert.equal(x.branches.length, 3);
  for (const branch of x.branches) assert.equal(new Set(branch.modules.map(module => module % 6)).size, 1);
  for (const m of [a, b]) {
    const svg = renderPower(m).svg;
    assert.equal((svg.match(/data-module=/g) || []).length, 24);
    assert.ok(!/NaN|undefined|Infinity/.test(svg));
  }
});
