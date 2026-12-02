import { fmt } from './model.mjs';

// 多列组按实际列分支；单列组保留上、左折返、右下引的三路布局。
export function powerBranches(group, cols) {
  const columns = [...new Set(group.map(module => module % cols))].sort((a, b) => a - b);
  if (columns.length > 1) return columns.map((col, index) => ({
    side: columns.length === 3 && index === 1 ? 'upper' : index === 0 ? 'left' : 'right',
    modules: group.filter(module => module % cols === col).sort((a, b) => a - b),
  }));
  const branches = [];
  let first = 0;
  for (let index = 0; index < 3; index++) {
    const count = Math.ceil((group.length - first) / (3 - index));
    if (count > 0) branches.push({ side: ['upper', 'left', 'right'][index], modules: group.slice(first, first + count) });
    first += count;
  }
  return branches;
}

// 在最多三列宽的区域内按相邻蛇形顺序分组，功率约束优先，尾组独立供电。
export function computePower(model) {
  const p = model.params;
  for (const key of ['moduleWatts', 'supplyWatts', 'voltage', 'loadPercent', 'modulesPerSupply']) {
    if (!Number.isFinite(p[key]) || p[key] <= 0) throw new Error('电源配置参数须大于 0。');
  }
  if (p.loadPercent > 100 || !Number.isInteger(p.modulesPerSupply) || p.modulesPerSupply > 32) throw new Error('负载比例不超过 100%，每台电源最多带载数为 1–32 的整数。');
  if (!Number.isInteger(p.powerGroupColumns) || p.powerGroupColumns < 1 || p.powerGroupColumns > 3) throw new Error('每组横向最多列数应为1–3的整数。');
  const capacity = Math.min(p.modulesPerSupply, Math.floor(p.supplyWatts * p.loadPercent / 100 / p.moduleWatts));
  if (capacity < 1) throw new Error('当前电源可用功率不足以带载一个模组，请调整电源配置。');
  const total = p.cols * p.rows;
  const groups = [];
  for (let firstCol = 0; firstCol < p.cols; firstCol += p.powerGroupColumns) {
    const regionWidth = Math.min(p.powerGroupColumns, p.cols - firstCol);
    const modules = [];
    for (let row = 0; row < p.rows; row++) {
      for (let offset = 0; offset < regionWidth; offset++) {
        const col = firstCol + (row % 2 === 0 ? offset : regionWidth - 1 - offset);
        modules.push(row * p.cols + col);
      }
    }
    for (let first = 0; first < modules.length; first += capacity) groups.push(modules.slice(first, first + capacity));
  }
  return { groups, capacity, total, totalWatts: total * p.moduleWatts, ratedWatts: groups.length * p.supplyWatts, regions: Math.ceil(p.cols / p.powerGroupColumns) };
}

// 符号与接线间距固定，网格按模组尺寸与最小可读间距计算。
export function powerGrid(model) {
  const cellWidth = Math.max(48, model.mw * 0.3), cellHeight = Math.max(40, model.mh * 0.3);
  const gridWidth = cellWidth * model.params.cols, gridHeight = cellHeight * model.params.rows;
  const width = Math.max(1080, gridWidth + 120), height = gridHeight + 240;
  return { cellWidth, cellHeight, gridWidth, gridHeight, width, height, left: (width - gridWidth) / 2, top: 120 };
}

// 根据本组模组坐标计算电源位置和正交支路，不拉伸固定电路模板。
export function layoutPowerGroup(model, group) {
  const grid = powerGrid(model), cols = model.params.cols;
  const rows = group.map(module => Math.floor(module / cols)), columns = group.map(module => module % cols);
  const firstRow = Math.min(...rows), lastRow = Math.max(...rows), firstCol = Math.min(...columns), lastCol = Math.max(...columns);
  const x = grid.left + (firstCol + lastCol + 1) / 2 * grid.cellWidth;
  const y = grid.top + (firstRow + lastRow + 1) / 2 * grid.cellHeight;
  const pw = 12, ph = 28, powerTop = y - ph / 2;
  const singleColumn = firstCol === lastCol;
  const branches = powerBranches(group, cols).map((branch, index, all) => {
    const col = branch.modules[0] % cols;
    const cellLeft = grid.left + col * grid.cellWidth;
    const firstY = grid.top + (Math.floor(branch.modules[0] / cols) + 0.5) * grid.cellHeight;
    const lastY = grid.top + (Math.floor(branch.modules.at(-1) / cols) + 0.5) * grid.cellHeight;
    const pinX = singleColumn ? x + (branch.side === 'left' ? -3 : branch.side === 'right' ? 3 : 0) : x + (index - (all.length - 1) / 2) * 4;
    const busX = singleColumn && branch.side === 'upper' ? x : cellLeft + (branch.side === 'left' ? 8 : grid.cellWidth - 8);
    const turnY = Math.min(powerTop - 6 - (singleColumn ? 0 : index * 5), firstY - 6);
    const terminalX = singleColumn && branch.side !== 'right' ? cellLeft + grid.cellWidth / 2 - 16 : cellLeft + grid.cellWidth / 2;
    let paths;
    if (singleColumn && branch.side === 'upper') paths = [`M${pinX} ${powerTop}V${Math.min(firstY, powerTop)}`];
    else {
      const joinY = Math.max(firstY, Math.min(lastY, turnY));
      paths = [`M${pinX} ${powerTop}V${turnY}H${busX}V${joinY}`, `M${busX} ${firstY}V${lastY}`];
    }
    return { ...branch, pinX, busX, terminalX, paths };
  });
  return { x, y, pw, ph, firstRow, firstCol, lastCol, branches };
}

// 在真实行列网格上逐组绘制电源、支路与模组接点。
export function renderPower(model) {
  const p = model.params, info = computePower(model);
  const { cellWidth, cellHeight, gridWidth, gridHeight, width, height, left, top } = powerGrid(model);
  const parts = [];
  const text = (x, y, value, size = 13, color = '#26384d') => parts.push(`<text x="${x}" y="${y}" font-size="${size}" fill="${color}" text-anchor="middle">${value}</text>`);
  const line = (x1, y1, x2, y2, color = '#db19e9', stroke = 1) => parts.push(`<line x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" stroke="${color}" stroke-width="${stroke}"/>`);
  text(width / 2, 34, 'LED 电源连接图 · 整屏模组供电分区', 23);
  text(width / 2, 62, `${p.cols}列 × ${p.rows}行　模组 ${fmt(model.mw)}×${fmt(model.mh)}mm　显示区域 ${fmt(model.width)}×${fmt(model.height)}mm`, 14);
  text(width / 2, 88, `指定 ${p.modulesPerSupply}块 / 台　功率限制后最多 ${info.capacity}块 / 台　横向最多 ${p.powerGroupColumns}列　电源 ${info.groups.length}台 × ${fmt(p.supplyWatts)}W`, 14);
  for (let col = 0; col <= p.cols; col++) line(left + col * cellWidth, top, left + col * cellWidth, top + gridHeight, '#969696', 0.8);
  for (let row = 0; row <= p.rows; row++) line(left, top + row * cellHeight, left + gridWidth, top + row * cellHeight, '#969696', 0.8);
  info.groups.forEach((group, index) => {
    const layout = layoutPowerGroup(model, group);
    const { x, y, pw, ph, firstRow, firstCol, lastCol } = layout;
    parts.push(`<g data-psu="${index + 1}" data-col="${firstCol + 1}" data-last-col="${lastCol + 1}" data-first-row="${firstRow + 1}" data-count="${group.length}"><title>PSU-${index + 1}：第${firstCol + 1}–${lastCol + 1}列，${group.length}块，${fmt(group.length * p.moduleWatts)}W</title>`);
    for (const [branchIndex, branch] of layout.branches.entries()) {
      parts.push(`<g data-branch="${branchIndex + 1}" data-side="${branch.side}" data-count="${branch.modules.length}">`);
      for (const route of branch.paths) parts.push(`<path data-route="${branch.side}" d="${route}" fill="none" stroke="#db19e9" stroke-width="1"/>`);
      for (const module of branch.modules) {
        const row = Math.floor(module / p.cols), col = module % p.cols, my = top + (row + 0.5) * cellHeight;
        parts.push(`<g data-module="R${row + 1}C${col + 1}"><title>R${row + 1}C${col + 1} → PSU-${index + 1} / 支路${branchIndex + 1}</title>`);
        line(branch.terminalX, my, branch.busX, my);
        parts.push('</g>');
      }
      parts.push('</g>');
    }
    parts.push(`<rect x="${x - pw / 2}" y="${y - ph / 2}" width="${pw}" height="${ph}" fill="white" stroke="#228822" stroke-width="1.8"/><rect x="${x - pw / 2 + pw * 0.2}" y="${y - ph / 2 + ph * 0.08}" width="${pw * 0.6}" height="${ph * 0.84}" fill="none" stroke="#228822" stroke-width="0.7"/>`);
    parts.push('</g>');
  });
  text(width / 2, top + gridHeight + 32, `电源数量：${info.groups.length}台　电源额定总功率：${fmt(info.ratedWatts / 1000)}kW　模组标称总功耗：${fmt(info.totalWatts / 1000)}kW`, 16);
  text(width / 2, height - 50, `绿色：电源　紫色：按组内模组坐标计算的供电支路（不区分正负极）　DC ${fmt(p.voltage)}V`, 12);
  text(width / 2, height - 25, '每组横向不超过3列，功率不足时减小组容量，区域尾组独立配置；电源符号固定大小，线路随实际布局重算。', 12);
  return { width, height, svg: `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}"><rect width="100%" height="100%" fill="white"/><g font-family="Microsoft YaHei, sans-serif">${parts.join('')}</g></svg>` };
}
