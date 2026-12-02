export const specifications = {
  module: { widthMm: 'decimal', heightMm: 'decimal', widthPx: 'integer', heightPx: 'integer', watts: 'decimal', connector: 'text' },
  power: { watts: 'decimal', voltage: 'decimal' },
  receiver: { maxWidthPx: 'integer', maxHeightPx: 'integer', maxPixels: 'integer', connector: 'text' },
  processor: { maxWidthPx: 'integer', maxHeightPx: 'integer', maxPixels: 'integer', ports: 'integer', pixelsPerPort: 'integer', controlModes: 'modes' },
  structure: { borderMm: 'nonnegative' },
  cabinet: { widthMm: 'decimal', heightMm: 'decimal', integratedPower: 'boolean', integratedReceiver: 'boolean' },
  distribution: { capacityKw: 'decimal', circuits: 'integer' },
  accessory: {},
};

export const optionalSpecifications = {
  module: { voltage: 'decimal' }, power: { maxModules: 'moduleLimit' },
  receiver: { moduleCols: 'moduleLimit', moduleRows: 'moduleLimit' },
};

export const units = ['个', '张', '台', '套', '根', '米', '㎡', '项', '次', '条'];
export const modes = ['sync', 'async', 'dual'];
export const moduleTypes = ['indoor', 'outdoor', 'flex', 'cob'];
export const accessoryKinds = ['magnet', 'ribbon', 'network', 'power5v', 'power220v'];
export const keyPattern = /^[a-zA-Z0-9_-]{1,64}$/;
const datePattern = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$/;
const isDate = value => typeof value === 'string' && datePattern.test(value) &&
  Number.isFinite(Date.parse(value)) && new Date(value).toISOString() === value;
const name = value => typeof value === 'string' && value.trim().length > 0 && value.length <= 160;
const keyed = value => typeof value === 'string' && keyPattern.test(value);
const integer = value => Number.isSafeInteger(value) && value > 0 && value <= 1000000000;
const decimal = value => typeof value === 'string' && /^(?:0|[1-9]\d{0,6})(?:\.\d{1,6})?$/.test(value);
const rank = value => Number.isSafeInteger(value) && value >= 0 && value <= 1000000;
const validators = {
  decimal: value => decimal(value) && Number(value) > 0,
  nonnegative: decimal,
  integer,
  moduleLimit: value => integer(value) && value <= 32,
  text: name,
  boolean: value => typeof value === 'boolean',
  modes: value => Array.isArray(value) && value.length > 0 && value.every(mode => modes.includes(mode)),
};
const object = value => value !== null && typeof value === 'object' && !Array.isArray(value);
const types = new Set(Object.keys(specifications));

export function validateRelease(input) {
  const issues = [];
  const issue = (field, code) => issues.push({ field, code });
  if (!object(input)) return { issues: [{ field: '', code: 'INVALID_DOCUMENT' }] };
  const collections = ['types', 'brands', 'items', 'variants', 'compatibility', 'priceBooks', 'prices'];
  for (const key of collections) {
    if (!Array.isArray(input[key]) || input[key].length > 1000 || !input[key].every(object)) {
      issue(key, 'INVALID_ROWS');
    }
  }
  if (issues.length) return { issues };
  function index(rows, field, idField = 'id') {
    const result = new Map();
    rows.forEach((row, i) => {
      const id = row[idField];
      if (!keyed(id) || result.has(id)) issue(`${field}.${i}.${idField}`, 'INVALID_OR_DUPLICATE_ID');
      result.set(id, row);
    });
    return result;
  }
  const typeIndex = index(input.types, 'types');
  const brandIndex = index(input.brands, 'brands');
  const itemIndex = index(input.items, 'items');
  const skuIndex = index(input.variants, 'variants', 'sku');
  const bookIndex = index(input.priceBooks, 'priceBooks');
  input.types.forEach((row, i) => {
    if (!moduleTypes.includes(row.id) || !name(row.name) || !rank(row.sortOrder)) issue(`types.${i}`, 'INVALID_TYPE');
  });
  input.brands.forEach((row, i) => {
    if (!name(row.name) || !rank(row.sortOrder)) issue(`brands.${i}`, 'INVALID_BRAND');
  });
  input.items.forEach((row, i) => {
    if (!types.has(row.kind) || !brandIndex.has(row.brandId) || !name(row.name) ||
        !name(row.model) || !rank(row.sortOrder) || typeof row.active !== 'boolean' ||
        (row.kind === 'module' ? !typeIndex.has(row.typeId) : row.typeId !== null)) {
      issue(`items.${i}`, 'INVALID_ITEM');
    }
  });
  input.variants.forEach((row, i) => {
    const item = itemIndex.get(row.itemId);
    if (!item || !types.has(item.kind) || !name(row.name) || !units.includes(row.unit) ||
        !rank(row.sortOrder) || typeof row.active !== 'boolean' || !object(row.spec)) {
      issue(`variants.${i}`, 'INVALID_VARIANT');
      return;
    }
    if (row.referenceOnly !== undefined && typeof row.referenceOnly !== 'boolean') {
      issue(`variants.${i}.referenceOnly`, 'INVALID_VARIANT');
    }
    const schema = { ...specifications[item.kind], ...optionalSpecifications[item.kind] };
    const required = row.referenceOnly
      ? item.kind === 'module' ? ['widthMm', 'heightMm', 'widthPx', 'heightPx'] : []
      : Object.keys(specifications[item.kind]);
    for (const key of new Set([...required, ...Object.keys(row.spec)])) {
      if (!Object.hasOwn(schema, key) || !validators[schema[key]](row.spec[key])) {
        issue(`variants.${i}.spec.${key}`, 'INVALID_TECHNICAL_FIELD');
      }
    }
  });
  const pairs = new Set();
  const kind = sku => itemIndex.get(skuIndex.get(sku)?.itemId)?.kind;
  input.compatibility.forEach(({ fromSku, toSku, relation }, i) => {
    const pair = JSON.stringify([fromSku, toSku, relation]);
    const relationKinds = {
      module_receiver: ['module', 'receiver'], receiver_processor: ['receiver', 'processor'],
      module_power: ['module', 'power'], module_cabinet: ['module', 'cabinet'],
    };
    const allowed = Object.hasOwn(relationKinds, relation) && relationKinds[relation];
    if (!allowed || kind(fromSku) !== allowed[0] || kind(toSku) !== allowed[1] || pairs.has(pair)) {
      issue(`compatibility.${i}`, 'INVALID_COMPATIBILITY');
    }
    pairs.add(pair);
  });
  input.priceBooks.forEach((row, i) => {
    if (!name(row.name) || row.currency !== 'CNY' || !rank(row.priority) ||
        !Array.isArray(row.roles) || !row.roles.length || row.roles.some(role => !['guest', 'member', 'admin'].includes(role))) {
      issue(`priceBooks.${i}`, 'INVALID_PRICE_BOOK');
    }
  });
  const intervals = new Map();
  input.prices.forEach((row, i) => {
    const variant = skuIndex.get(row.sku);
    if (!variant || !bookIndex.has(row.bookId) || row.unit !== variant.unit ||
        !Number.isSafeInteger(row.unitPriceFen) || row.unitPriceFen < 0 || row.unitPriceFen > 100000000000 ||
        !['exclusive', 'inclusive'].includes(row.taxBasis) || !Number.isInteger(row.taxBps) ||
        row.taxBps < 0 || row.taxBps > 2500 || !name(row.source) || !isDate(row.startAt) ||
        (row.endAt !== null && (!isDate(row.endAt) || row.endAt <= row.startAt))) {
      issue(`prices.${i}`, 'INVALID_PRICE');
      return;
    }
    const key = JSON.stringify([row.bookId, row.sku]);
    const prior = intervals.get(key) ?? [];
    if (prior.some(other => (!other.endAt || row.startAt < other.endAt) &&
        (!row.endAt || other.startAt < row.endAt))) issue(`prices.${i}`, 'OVERLAPPING_PRICE');
    prior.push(row);
    intervals.set(key, prior);
  });
  validateRules(input.rules, skuIndex, itemIndex, issue);
  if (issues.length) return { issues };
  // Strip imported fields that are not in the data contract before storage.
  const fields = {
    types: ['id', 'name', 'sortOrder'], brands: ['id', 'name', 'sortOrder'],
    items: ['id', 'kind', 'typeId', 'brandId', 'name', 'model', 'active', 'sortOrder'],
    variants: ['sku', 'itemId', 'name', 'unit', 'active', 'sortOrder', 'spec', 'referenceOnly'],
    compatibility: ['fromSku', 'toSku', 'relation'],
    priceBooks: ['id', 'name', 'currency', 'priority', 'roles'],
    prices: ['sku', 'bookId', 'unit', 'unitPriceFen', 'taxBasis', 'taxBps', 'source', 'startAt', 'endAt'],
  };
  const document = Object.fromEntries(collections.map(key => [
    key, input[key].map(row => Object.fromEntries(fields[key].map(field => [field, row[field]]))),
  ]));
  const r = input.rules;
  document.rules = {
    defaultTypeId: r.defaultTypeId, controlMode: r.controlMode, loadTier: r.loadTier,
    defaultSkus: Object.fromEntries(['module', 'power', 'receiver', 'processor'].map(kind => [kind, r.defaultSkus[kind] ?? null])),
    accessories: r.accessories.map(({ kind, sku, enabled }) => ({ kind, sku, enabled })),
    spareBps: r.spareBps, markupBps: r.markupBps, taxBps: r.taxBps, rounding: r.rounding, validityDays: r.validityDays,
    ...(r.catalogEstimates ? { catalogEstimates: true } : {}),
  };
  return { issues, document };
}

function validateRules(r, skus, items, issue) {
  const activeKind = sku => {
    const variant = skus.get(sku);
    const item = items.get(variant?.itemId);
    return variant?.active && item?.active ? item.kind : null;
  };
  if (!object(r) || !object(r.defaultSkus) || !Array.isArray(r.accessories) ||
      !r.accessories.every(object) || ![4, 6, 8, 10].includes(r.loadTier) ||
      !modes.includes(r.controlMode) || r.rounding !== 'half_up_fen' ||
      (r.catalogEstimates !== undefined && typeof r.catalogEstimates !== 'boolean') ||
      !integer(r.validityDays) || r.validityDays > 365 ||
      ![['spareBps', 10000], ['markupBps', 10000], ['taxBps', 2500]]
        .every(([field, max]) => Number.isInteger(r[field]) && r[field] >= 0 && r[field] <= max)) {
    issue('rules', 'INVALID_RULES');
    return;
  }
  for (const kind of ['module', 'power', 'receiver', 'processor']) {
    if (activeKind(r.defaultSkus[kind]) !== kind) issue(`rules.defaultSkus.${kind}`, 'INVALID_DEFAULT_SKU');
  }
  const module = items.get(skus.get(r.defaultSkus.module)?.itemId);
  const processor = skus.get(r.defaultSkus.processor);
  if (!module || module.typeId !== r.defaultTypeId) issue('rules.defaultTypeId', 'INVALID_DEFAULT_TYPE');
  if (!processor?.referenceOnly && !processor?.spec?.controlModes?.includes?.(r.controlMode)) issue('rules.controlMode', 'INVALID_DEFAULT_MODE');
  const distinct = new Set();
  r.accessories.forEach(({ kind, sku, enabled }, i) => {
    if (!accessoryKinds.includes(kind) || distinct.has(kind) ||
        activeKind(sku) !== 'accessory' || typeof enabled !== 'boolean') {
      issue(`rules.accessories.${i}`, 'INVALID_ACCESSORY');
    }
    distinct.add(kind);
  });
  if (r.accessories.length !== accessoryKinds.length) issue('rules.accessories', 'INCOMPLETE_ACCESSORIES');
}

export function choosePrice(document, sku, role, at) {
  const books = document.priceBooks.filter(book => book.roles.includes(role))
    .sort((a, b) => a.priority - b.priority || a.id.localeCompare(b.id, 'en'));
  for (const book of books) {
    const entry = document.prices.find(row => row.sku === sku && row.bookId === book.id &&
      row.startAt <= at && (row.endAt === null || at < row.endAt));
    if (entry) return entry;
  }
  return null;
}
