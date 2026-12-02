import { ApiError } from '../http.js';
import { choosePrice, modes, units } from './model.js';

const scale = 1000000n;
const areaScale = scale ** 3n;
const divRound = (value, divisor) => (value * 2n + divisor) / (2n * divisor);
const ceil = (value, divisor) => (value + divisor - 1n) / divisor;
const issue = (code, field) => ({ code, field, severity: 'warning' });
function reject(code) { throw new ApiError(400, code); }
function decimal(value, code, allowZero = false) {
  if (typeof value !== 'string' || !/^(?:0|[1-9]\d{0,6})(?:\.\d{1,6})?$/.test(value)) reject(code);
  const [whole, fraction = ''] = value.split('.');
  const result = BigInt(whole) * scale + BigInt(fraction.padEnd(6, '0'));
  if (!allowZero && !result) reject(code);
  return result;
}
function asDecimal(value, digits = 6) {
  const base = 10n ** BigInt(digits);
  const sign = value < 0n ? '-' : '';
  if (value < 0n) value = -value;
  const fraction = String(value % base).padStart(digits, '0').replace(/0+$/, '');
  return sign + String(value / base) + (fraction ? '.' + fraction : '');
}
function integer(value, min, max, code) {
  if (!Number.isSafeInteger(value) || value < min || value > max) reject(code);
  return value;
}
function record(value, code) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) reject(code);
  return value;
}
function nearest(target, module) {
  const whole = target / module;
  return Number((target % module) * 2n > module ? whole + 1n : (whole || 1n));
}

export function layoutScreen(layout, spec) {
  record(layout, 'INVALID_DIMENSION');
  if (layout.direction !== undefined && !['horizontal', 'vertical'].includes(layout.direction)) reject('INVALID_DIMENSION');
  const vertical = layout.direction === 'vertical';
  const width = decimal(vertical ? spec.heightMm : spec.widthMm, 'INVALID_DIMENSION');
  const height = decimal(vertical ? spec.widthMm : spec.heightMm, 'INVALID_DIMENSION');
  if (layout.moduleWidthMm !== undefined && decimal(layout.moduleWidthMm, 'INVALID_DIMENSION') !== width ||
      layout.moduleHeightMm !== undefined && decimal(layout.moduleHeightMm, 'INVALID_DIMENSION') !== height) {
    reject('DRAWING_MODULE_MISMATCH');
  }
  let cols, rows, targetWidth, targetHeight;
  if (layout.mode === 'target_size') {
    targetWidth = decimal(layout.widthMm, 'INVALID_DIMENSION');
    targetHeight = decimal(layout.heightMm, 'INVALID_DIMENSION');
    cols = nearest(targetWidth, width);
    rows = nearest(targetHeight, height);
  } else if (layout.mode === 'locked_grid') {
    cols = integer(layout.cols, 1, 1000, 'INVALID_DIMENSION');
    rows = integer(layout.rows, 1, 1000, 'INVALID_DIMENSION');
  } else reject('INVALID_DIMENSION');
  if (cols > 1000 || rows > 1000 || cols * rows > 100000) reject('CAPACITY_EXCEEDED');
  const widthMm = BigInt(cols) * width, heightMm = BigInt(rows) * height;
  const border = layout.borderMm == null ? null : decimal(layout.borderMm, 'INVALID_DIMENSION', true);
  const outerW = border === null ? null : widthMm + 2n * border;
  const outerH = border === null ? null : heightMm + 2n * border;
  const moduleWidthPx = vertical ? spec.heightPx : spec.widthPx;
  const moduleHeightPx = vertical ? spec.widthPx : spec.heightPx;
  const widthPx = cols * moduleWidthPx, heightPx = rows * moduleHeightPx;
  if (!Number.isSafeInteger(widthPx * heightPx)) reject('CAPACITY_EXCEEDED');
  return {
    cols, rows, modules: cols * rows, direction: vertical ? 'vertical' : 'horizontal',
    moduleWidthMm: asDecimal(width), moduleHeightMm: asDecimal(height),
    moduleWidthPx, moduleHeightPx, widthPx, heightPx, totalPixels: widthPx * heightPx,
    widthMm: asDecimal(widthMm), heightMm: asDecimal(heightMm), areaM2: asDecimal(widthMm * heightMm, 18),
    borderMm: border === null ? null : asDecimal(border),
    structureAreaM2: outerW === null ? null : asDecimal(outerW * outerH, 18),
    targetWidthMm: targetWidth === undefined ? null : asDecimal(targetWidth),
    targetHeightMm: targetHeight === undefined ? null : asDecimal(targetHeight),
    widthDeltaMm: targetWidth === undefined ? null : asDecimal(widthMm - targetWidth),
    heightDeltaMm: targetHeight === undefined ? null : asDecimal(heightMm - targetHeight),
  };
}

export function powerPlan(screen, config) {
  const { cols, rows } = screen;
  const tiers = integer(config.modulesPerSupply, 1, 32, 'INVALID_POWER_CONFIG');
  const region = integer(config.groupColumns, 1, 3, 'INVALID_POWER_CONFIG');
  const load = integer(config.loadBps, 1, 10000, 'INVALID_POWER_CONFIG');
  const supply = decimal(config.supplyWatts, 'INVALID_POWER_CONFIG');
  const module = decimal(config.moduleWatts, 'INVALID_POWER_CONFIG');
  const rated = config.ratedModules === undefined ? tiers : integer(config.ratedModules, 1, 32, 'INVALID_POWER_CONFIG');
  const capacity = Math.min(tiers, rated, Number(supply * BigInt(load) / (10000n * module)));
  if (capacity < 1) return null;
  let quantity = 0;
  // Drawing groups each region separately; the snake traversal affects membership, not the count.
  for (let start = 0; start < cols; start += region) {
    quantity += Math.ceil(rows * Math.min(region, cols - start) / capacity);
  }
  return {
    quantity, capacity, groupColumns: region, regions: Math.ceil(cols / region),
    moduleWatts: config.moduleWatts, supplyWatts: config.supplyWatts,
    ratedWatts: asDecimal(supply * BigInt(quantity)),
    totalModuleWatts: asDecimal(module * BigInt(rows * cols)),
    loadBps: load, reason: 'REGIONAL_SNAKE_GROUPING',
  };
}

function controlPlan(screen, receiver, processor) {
  const { cols, rows, moduleWidthPx: w, moduleHeightPx: h } = screen;
  const r = receiver.spec, p = processor.spec;
  if (screen.widthPx > p.maxWidthPx || screen.heightPx > p.maxHeightPx || screen.totalPixels > p.maxPixels) return null;
  const pixels = w * h;
  const maxCells = Math.floor(Math.min(r.maxPixels, p.pixelsPerPort) / pixels);
  let best;
  for (let columns = 1; columns <= Math.min(cols, Math.floor(r.maxWidthPx / w), maxCells); columns++) {
    const height = Math.min(rows, Math.floor(r.maxHeightPx / h), Math.floor(maxCells / columns));
    if (height < 1) continue;
    const count = Math.ceil(cols / columns) * Math.ceil(rows / height);
    if (count > 1000 || (best && count > best.receiverCount)) continue;
    const partitions = [];
    for (let row = 0; row < rows; row += height) {
      for (let col = 0; col < cols; col += columns) {
        const partRows = Math.min(height, rows - row), partCols = Math.min(columns, cols - col);
        partitions.push({ row, col, rows: partRows, cols: partCols, pixels: partRows * partCols * pixels });
      }
    }
    // Preserve scan order for installation. Edges are never split between two ports.
    const ports = [];
    for (const [index, part] of partitions.entries()) {
      let port = ports.at(-1);
      if (!port || port.pixels + part.pixels > p.pixelsPerPort) {
        port = { port: ports.length + 1, pixels: 0, receivers: [] };
        ports.push(port);
      }
      port.pixels += part.pixels;
      port.receivers.push(index + 1);
    }
    if (ports.length > p.ports) continue;
    if (!best || count < best.receiverCount || ports.length < best.ports.length) {
      best = { receiverCount: count, partitions, ports };
    }
  }
  return best;
}

function estimatedControl(screen, receivers, processors, compare) {
  const pixelsPerPort = 655000;
  const { moduleWidthPx, moduleHeightPx } = screen;
  let best;
  for (const { variant: receiver, price: receiverPrice } of receivers) {
    const { moduleCols, moduleRows } = receiver.spec;
    const bounds = { spec: {
      maxWidthPx: moduleCols * Math.max(1, Math.floor(128 / moduleWidthPx)) * moduleWidthPx,
      maxHeightPx: Math.min(moduleRows, Math.max(1, Math.floor(1350 / moduleHeightPx))) * moduleHeightPx,
      maxPixels: pixelsPerPort,
    } };
    for (const { variant: processor, price: processorPrice } of processors) {
      const plan = controlPlan(screen, bounds, { spec: {
        ...processor.spec, pixelsPerPort, maxWidthPx: screen.widthPx, maxHeightPx: screen.heightPx,
      } });
      if (!plan) continue;
      const cost = receiverPrice == null || processorPrice == null ? Infinity : receiverPrice * plan.receiverCount + processorPrice;
      const candidate = { receiver, processor, plan, cost, estimated: true };
      if (!best || compare(candidate, best) < 0) best = candidate;
    }
  }
  return best;
}

function qty(value) {
  if (typeof value !== 'string' || !/^(?:0|[1-9]\d{0,14})(?:\.\d{1,18})?$/.test(value)) reject('INVALID_QUANTITY');
  const [whole, fraction = ''] = value.split('.');
  return BigInt(whole) * areaScale + BigInt(fraction.padEnd(18, '0'));
}

export function calculateAmounts(lines, { areaM2, markupBps, taxBps, overrides, visible }) {
  const output = [];
  let subtotal = 0n;
  let missing = false;
  const allowed = new Set(lines.map(line => line.lineKey));
  if (Object.keys(overrides).some(key => !allowed.has(key))) reject('INVALID_OVERRIDE');
  if (!visible && Object.keys(overrides).length) throw new ApiError(403, 'PRICE_FORBIDDEN');
  for (const { baseFen, ...line } of lines) {
    const override = overrides[line.lineKey];
    if (override !== undefined) integer(override, 0, 100000000000, 'INVALID_OVERRIDE');
    if (!visible) {
      output.push(line);
      continue;
    }
    const price = override !== undefined ? BigInt(override) : baseFen == null ? null :
      divRound(BigInt(baseFen) * BigInt(10000 + markupBps), 10000n);
    const amount = price === null || line.quantity === null ? null : divRound(qty(line.quantity) * price, areaScale);
    if (amount === null) missing = true;
    else subtotal += amount;
    if (subtotal > 799999999999999n) reject('AMOUNT_LIMIT_EXCEEDED');
    output.push({ ...line, unitPriceFen: price === null ? null : Number(price), amountFen: amount === null ? null : Number(amount) });
  }
  if (!visible || missing) return { items: output, summary: null, missing };
  const tax = divRound(subtotal * BigInt(taxBps), 10000n);
  const total = subtotal + tax;
  const average = divRound(total * areaScale, qty(areaM2));
  if (average > 999999999999999n) reject('AMOUNT_LIMIT_EXCEEDED');
  return { items: output, missing, summary: {
    subtotalFen: Number(subtotal), taxFen: Number(tax), totalFen: Number(total), averageFenPerM2: Number(average),
    markupBps, taxBps, roundingAdjustmentFen: 0,
  } };
}

function priceFen(doc, sku, role, at) {
  const price = choosePrice(doc, sku, role, at);
  if (!price) return null;
  return price.taxBasis === 'exclusive' ? price.unitPriceFen : Number(
    divRound(BigInt(price.unitPriceFen) * 10000n, BigInt(10000 + price.taxBps)));
}

export function calculateQuote(doc, body, role, versions, at = new Date().toISOString()) {
  record(body, 'INVALID_QUOTE');
  const items = new Map(doc.items.filter(item => item.active).map(item => [item.id, item]));
  const variants = new Map(doc.variants.filter(row => row.active && items.has(row.itemId)).map(row => [row.sku, row]));
  const defaults = doc.rules.defaultSkus;
  const byKind = (sku, kind) => {
    const variant = variants.get(sku);
    if (!variant || items.get(variant.itemId).kind !== kind) reject('VARIANT_UNAVAILABLE');
    return variant;
  };
  const module = byKind(body.moduleSku ?? defaults.module, 'module');
  const screen = layoutScreen(body.layout, module.spec);
  const priceRole = role ?? 'guest';
  const visible = Boolean(role && body.manualPricing === true) || doc.priceBooks.some(book => book.roles.includes(priceRole));
  const estimates = doc.rules.catalogEstimates === true;
  const issues = [], lines = [];
  const add = (lineKey, group, variant, quantity) => {
    if (!estimates && variant.referenceOnly && lineKey !== 'spares') issues.push(issue('SPEC_REVIEW_REQUIRED', lineKey));
    lines.push({
    lineKey, group, sku: variant.sku, itemId: variant.itemId, name: items.get(variant.itemId).name,
    specification: variant.name, unit: variant.unit, quantity: quantity === null ? null : String(quantity),
    baseFen: visible ? priceFen(doc, variant.sku, priceRole, at) : null,
    });
  };
  const links = new Set(doc.compatibility.map(link => [link.fromSku, link.toSku, link.relation].join(':')));
  const linked = (fromSku, toSku, relation) => links.has([fromSku, toSku, relation].join(':'));

  for (const key of ['controlBrandId', 'powerBrandId']) {
    const value = body[key];
    if (value !== undefined && value !== '' && !doc.brands.some(row => row.id === value)) reject('INVALID_FILTER');
  }
  const brandMatches = (variant, brand) => !brand || items.get(variant.itemId).brandId === brand;
  const chosen = record(body.equipmentSkus ?? {}, 'VARIANT_UNAVAILABLE');
  const choices = record(body.equipmentChoices ?? {}, 'INVALID_EQUIPMENT_CHOICE');
  const kinds = ['power', 'receiver', 'processor', 'structure', 'cabinet', 'distribution'];
  for (const [kind, sku] of Object.entries(chosen)) {
    if (!kinds.includes(kind)) reject('VARIANT_UNAVAILABLE');
    byKind(sku, kind);
  }
  for (const [kind, choice] of Object.entries(choices)) {
    if (!kinds.includes(kind) || !['default', 'specific', 'own'].includes(choice) ||
        (choice === 'specific' && !chosen[kind])) reject('INVALID_EQUIPMENT_CHOICE');
  }
  const selection = kind => chosen[kind] ?? defaults[kind];
  const own = kind => choices[kind] === 'own' ||
    (['structure', 'cabinet', 'distribution'].includes(kind) && !selection(kind));
  const equipment = {};
  add('module', 'screen', module, screen.modules);
  const spares = integer(body.spareBps ?? doc.rules.spareBps, 0, 10000, 'INVALID_SPARE_RATE');
  if (spares) add('spares', 'screen', module, Math.ceil(screen.modules * spares / 10000));
  const cabinet = selection('cabinet') ? byKind(selection('cabinet'), 'cabinet') : null;
  const suppliedCabinet = cabinet && !own('cabinet');
  if (suppliedCabinet && !linked(module.sku, cabinet.sku, 'module_cabinet')) {
    issues.push(issue(estimates && cabinet.referenceOnly ? 'ESTIMATED_EQUIPMENT' : 'NO_COMPATIBLE_DEVICE', 'cabinet'));
  }

  const drawing = body.drawingPower == null ? null : record(body.drawingPower, 'INVALID_POWER_CONFIG');
  const expectedVoltage = drawing?.voltage ?? module.spec.voltage;
  const voltageMatches = variant => expectedVoltage === undefined ||
    decimal(expectedVoltage, 'INVALID_POWER_CONFIG') === decimal(variant.spec.voltage, 'INVALID_POWER_CONFIG');
  const compatiblePower = [...variants.values()].filter(variant => items.get(variant.itemId).kind === 'power' &&
    !variant.referenceOnly && brandMatches(variant, body.powerBrandId) && voltageMatches(variant) && linked(module.sku, variant.sku, 'module_power'))
    .sort((a, b) => Number(b.sku === defaults.power) - Number(a.sku === defaults.power) ||
      a.sortOrder - b.sortOrder || a.sku.localeCompare(b.sku, 'en'));
  const power = chosen.power ? byKind(chosen.power, 'power') : own('power') ? null :
    compatiblePower[0] ?? null;
  if (suppliedCabinet && cabinet.spec.integratedPower) {
    equipment.power = { status: 'included', quantity: 0 };
  } else if ((drawing && !power?.referenceOnly) || (power && !power.referenceOnly && module.spec.watts)) {
    const config = {
      supplyWatts: drawing?.supplyWatts ?? power?.spec.watts,
      moduleWatts: drawing?.moduleWatts ?? module.spec.watts,
      loadBps: drawing?.loadBps ?? body.loadBps ?? 8000,
      modulesPerSupply: drawing?.modulesPerSupply ?? body.loadTier ?? doc.rules.loadTier,
      groupColumns: drawing?.groupColumns ?? 3,
      ratedModules: power?.spec.maxModules,
    };
    const plan = powerPlan(screen, config);
    if (!plan) issues.push(issue('CAPACITY_EXCEEDED', 'power'));
    const voltageMismatch = power?.spec.voltage !== undefined && module.spec.voltage !== undefined &&
      decimal(module.spec.voltage, 'INVALID_POWER_CONFIG') !== decimal(power.spec.voltage, 'INVALID_POWER_CONFIG');
    if (!own('power') && (!power || !linked(module.sku, power.sku, 'module_power') || voltageMismatch)) {
      issues.push(issue('NO_COMPATIBLE_DEVICE', 'power'));
    }
    if (drawing && power && !power.referenceOnly && module.spec.watts && (decimal(drawing.supplyWatts, 'INVALID_POWER_CONFIG') !== decimal(power.spec.watts, 'INVALID_POWER_CONFIG') ||
        decimal(drawing.voltage, 'INVALID_POWER_CONFIG') !== decimal(power.spec.voltage, 'INVALID_POWER_CONFIG') ||
        decimal(drawing.moduleWatts, 'INVALID_POWER_CONFIG') !== decimal(module.spec.watts, 'INVALID_POWER_CONFIG'))) {
      issues.push(issue('DRAWING_POWER_SPEC_MISMATCH', 'power'));
    }
    equipment.power = { status: own('power') ? 'own' : plan && power ? 'selected' : 'unavailable', sku: power?.sku ?? null, ...plan };
    if (power && !own('power')) add('power', 'equipment', power, plan?.quantity ?? null);
  } else {
    equipment.power = { status: own('power') ? 'own' : 'unavailable', quantity: estimates && own('power') ? 0 : null };
    if (!own('power')) {
      const reference = power ?? [...variants.values()].find(variant => variant.referenceOnly &&
        items.get(variant.itemId).kind === 'power' && brandMatches(variant, body.powerBrandId) &&
        (body.powerBrandId || variant.sku === defaults.power));
      if (reference) {
        const data = estimates && reference.referenceOnly;
        const capacity = data ? integer(drawing?.modulesPerSupply ?? body.loadTier ?? doc.rules.loadTier, 1, 32, 'INVALID_POWER_CONFIG') : null;
        const quantity = capacity === null ? null : Math.ceil(screen.modules / capacity);
        const ratedWatts = quantity !== null && reference.spec.watts ?
          asDecimal(decimal(reference.spec.watts, 'INVALID_POWER_CONFIG') * BigInt(quantity)) : null;
        equipment.power = { status: data ? 'estimated' : 'needs_review', quantity, capacity, ratedWatts, sku: reference.sku };
        if (data) issues.push(issue('ESTIMATED_EQUIPMENT', 'power'));
        add('power', 'equipment', reference, quantity);
      } else {
        issues.push(issue('NO_COMPATIBLE_DEVICE', 'power'));
      }
    }
  }

  const mode = body.controlMode ?? doc.rules.controlMode;
  if (!modes.includes(mode)) reject('INVALID_CONTROL_MODE');
  const receivers = [], processors = [];
  for (const variant of variants.values()) {
    const kind = items.get(variant.itemId).kind;
    if (variant.referenceOnly || !brandMatches(variant, body.controlBrandId)) continue;
    if (kind === 'receiver' && (!chosen.receiver || chosen.receiver === variant.sku) &&
        (!own('receiver') || chosen.receiver) && variant.spec.connector === module.spec.connector &&
        linked(module.sku, variant.sku, 'module_receiver')) receivers.push(variant);
    if (kind === 'processor' && (!chosen.processor || chosen.processor === variant.sku) &&
        (!own('processor') || chosen.processor) && variant.spec.controlModes.some(value => value === mode || value === 'dual')) processors.push(variant);
  }
  const receiverIndex = new Map(receivers.map(row => [row.sku, row]));
  const processorIndex = new Map(processors.map(row => [row.sku, row]));
  const compare = (a, b) => a.plan.receiverCount - b.plan.receiverCount || a.cost - b.cost ||
    a.receiver.sku.localeCompare(b.receiver.sku, 'en') || a.processor.sku.localeCompare(b.processor.sku, 'en');
  let control;
  let pairedControl = false;
  for (const link of doc.compatibility) {
    if (link.relation !== 'receiver_processor') continue;
    const receiver = receiverIndex.get(link.fromSku), processor = processorIndex.get(link.toSku);
    if (!receiver || !processor) continue;
    pairedControl = true;
    const plan = controlPlan(screen, receiver, processor);
    if (!plan) continue;
    const r = visible ? priceFen(doc, receiver.sku, priceRole, at) : null;
    const p = visible ? priceFen(doc, processor.sku, priceRole, at) : null;
    const candidate = { receiver, processor, plan, cost: r === null || p === null ? Infinity : r * plan.receiverCount + p };
    if (!control || compare(candidate, control) < 0) control = candidate;
  }
  if (!control && estimates) {
    const controlBrand = body.controlBrandId || items.get(variants.get(defaults.receiver)?.itemId)?.brandId;
    const candidates = kind => [...variants.values()].filter(variant => variant.referenceOnly &&
      items.get(variant.itemId).kind === kind && brandMatches(variant, controlBrand) &&
      (!chosen[kind] || variant.sku === chosen[kind]));
    const cards = candidates('receiver').filter(row => row.spec.moduleCols && row.spec.moduleRows);
    const matchingCards = cards.filter(row => !module.spec.connector || row.spec.connector === module.spec.connector);
    const processors = candidates('processor').filter(row => row.spec.ports && row.spec.maxPixels &&
      row.spec.controlModes?.some(value => value === mode || value === 'dual'));
    const withPrices = rows => rows.map(variant => ({ variant, price: visible ? priceFen(doc, variant.sku, priceRole, at) : null }));
    control = estimatedControl(screen, withPrices(matchingCards), withPrices(processors), compare);
  }
  const includedReceiver = Boolean(suppliedCabinet && cabinet.spec.integratedReceiver);
  if (control) {
    if (control.estimated) issues.push(issue('ESTIMATED_EQUIPMENT', 'control'));
    equipment.control = { ...control.plan, receiverSku: control.receiver.sku, processorSku: control.processor.sku,
      receiverStatus: includedReceiver ? 'included' : own('receiver') ? 'own' : 'selected',
      processorStatus: own('processor') ? 'own' : 'selected',
      reason: control.estimated ? 'CATALOG_ESTIMATE' : 'COMPATIBILITY_AND_PIXEL_CAPACITY' };
    if (!includedReceiver && !own('receiver')) add('receiver', 'equipment', control.receiver, control.plan.receiverCount);
    if (!own('processor')) add('processor', 'equipment', control.processor, 1);
  } else {
    equipment.control = { receiverStatus: includedReceiver ? 'included' : own('receiver') ? 'own' : 'unavailable',
      processorStatus: own('processor') ? 'own' : 'unavailable' };
    if (!own('receiver') || !own('processor')) issues.push(issue(pairedControl ? 'CAPACITY_EXCEEDED' : 'NO_COMPATIBLE_DEVICE', 'control'));
  }

  for (const kind of ['structure', 'cabinet', 'distribution']) {
    const sku = selection(kind);
    equipment[kind] = { status: own(kind) ? 'own' : 'selected', sku: sku ?? null };
    if (own(kind)) continue;
    const variant = byKind(sku, kind);
    let quantity = '1';
    if (kind === 'structure') {
      quantity = screen.structureAreaM2;
      if (quantity === null && estimates && variant.spec.borderMm !== undefined) {
        const border = 2n * decimal(variant.spec.borderMm, 'INVALID_DIMENSION', true);
        quantity = asDecimal((decimal(screen.widthMm, 'INVALID_DIMENSION') + border) *
          (decimal(screen.heightMm, 'INVALID_DIMENSION') + border), 18);
      }
    }
    if (kind === 'cabinet') quantity = variant.unit === '㎡' ? screen.areaM2 : variant.referenceOnly ? null :
      String(ceil(decimal(screen.widthMm, 'INVALID_DIMENSION'), decimal(variant.spec.widthMm, 'INVALID_DIMENSION')) *
        ceil(decimal(screen.heightMm, 'INVALID_DIMENSION'), decimal(variant.spec.heightMm, 'INVALID_DIMENSION')));
    if (kind === 'distribution' && variant.spec.capacityKw != null && equipment.power?.ratedWatts != null &&
        decimal(equipment.power.ratedWatts, 'INVALID_POWER_CONFIG') > decimal(variant.spec.capacityKw, 'INVALID_POWER_CONFIG') * 1000n) {
      issues.push(issue('CAPACITY_EXCEEDED', 'distribution'));
    }
    if (quantity === null) issues.push(issue('MISSING_BORDER', kind));
    add(kind, 'equipment', variant, quantity);
  }

  const accessories = record(body.accessories ?? {}, 'INVALID_ACCESSORIES');
  if (Object.entries(accessories).some(([kind, enabled]) =>
    !doc.rules.accessories.some(rule => rule.kind === kind) || typeof enabled !== 'boolean')) reject('INVALID_ACCESSORIES');
  for (const accessory of doc.rules.accessories) {
    if (!(accessories[accessory.kind] ?? accessory.enabled)) continue;
    const quantity = {
      magnet: screen.modules, ribbon: screen.modules,
      network: control?.plan.receiverCount, power5v: control?.plan.receiverCount,
      power220v: equipment.power.quantity,
    }[accessory.kind];
    if (quantity == null) issues.push(issue('ACCESSORY_QUANTITY_UNKNOWN', accessory.kind));
    if (quantity !== 0) add('accessory:' + accessory.kind, 'accessories', byKind(accessory.sku, 'accessory'), quantity ?? null);
  }

  const validityDays = integer(body.validityDays ?? doc.rules.validityDays, 1, 365, 'INVALID_VALIDITY');
  const custom = body.customItems ?? [];
  if (!Array.isArray(custom) || custom.length > 24) reject('INVALID_CUSTOM_ITEM');
  if (custom.length && !visible) throw new ApiError(403, 'PRICE_FORBIDDEN');
  const customIds = new Set();
  for (const row of custom) {
    record(row, 'INVALID_CUSTOM_ITEM');
    if (typeof row.id !== 'string' || !/^[a-zA-Z0-9_-]{1,40}$/.test(row.id) || customIds.has(row.id) ||
        typeof row.name !== 'string' || !row.name.trim() || row.name.length > 120 || !units.includes(row.unit)) reject('INVALID_CUSTOM_ITEM');
    if (row.notes != null && (typeof row.notes !== 'string' || row.notes.length > 240)) reject('INVALID_CUSTOM_ITEM');
    customIds.add(row.id);
    const quantity = row.quantityMode === 'screen_area' ? screen.areaM2 : row.quantity;
    if (qty(quantity) === 0n) reject('INVALID_QUANTITY');
    lines.push({ lineKey: 'custom:' + row.id, group: 'custom', sku: null, name: row.name.trim(),
      specification: row.notes?.trim() ?? '', quantity, unit: row.unit,
      baseFen: integer(row.unitPriceFen, 0, 100000000000, 'INVALID_CUSTOM_ITEM') });
  }

  const markupBps = integer(body.markupBps ?? doc.rules.markupBps, 0, 10000, 'INVALID_MARKUP');
  const taxBps = integer(body.taxBps ?? doc.rules.taxBps, 0, 2500, 'INVALID_TAX');
  const technicalReview = issues.some(entry => entry.code !== 'ESTIMATED_EQUIPMENT');
  const money = calculateAmounts(lines, { areaM2: screen.areaM2, markupBps, taxBps, visible,
    overrides: record(body.overrides ?? {}, 'INVALID_OVERRIDE') });
  if (money.missing) {
    issues.push(...money.items.filter(item => item.unitPriceFen === null).map(item => issue('MISSING_PRICE', item.lineKey)));
  }
  return {
    versions, validityDays, screen, equipment, items: money.items, issues,
    summary: technicalReview ? null : money.summary,
    priceVisibility: visible ? 'visible' : 'hidden',
    status: technicalReview ? 'needs_review' : money.summary !== null ? 'priced' : 'unpriced',
  };
}
