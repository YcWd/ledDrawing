import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { optionalSpecifications, specifications, validateRelease } from '../src/quote/model.js';

function parseCsv(source, file) {
  const rows = [];
  let row = [];
  let field = '';
  let quoted = false;
  let closed = false;
  for (let i = 0; i <= source.length; i++) {
    const ch = source[i] ?? '\n';
    if (quoted) {
      if (ch !== '"') field += ch;
      else if (source[i + 1] === '"') {
        field += '"';
        i++;
      } else {
        quoted = false;
        closed = true;
      }
    } else if (ch === '\r' && source[i + 1] === '\n') {
      continue;
    } else if (ch === ',' || ch === '\n') {
      row.push(field);
      field = '';
      closed = false;
      if (ch === '\n') {
        if (row.length > 1 || row[0]) rows.push(row);
        row = [];
      }
    } else if (ch === '"' && !field && !closed) {
      quoted = true;
    } else if (closed || ch === '"') {
      throw new Error(`${file} CSV 第 ${rows.length + 1} 条记录引号格式错误`);
    } else {
      field += ch;
    }
  }
  if (quoted) throw new Error(`${file} CSV 有未闭合引号`);
  const columns = rows.shift();
  if (!columns || new Set(columns).size !== columns.length || columns.includes('')) {
    throw new Error(`${file} CSV 表头无效`);
  }
  return rows.map((cells, i) => {
    if (cells.length !== columns.length) throw new Error(`${file} CSV 第 ${i + 2} 条记录列数错误`);
    return Object.fromEntries(columns.map((column, j) => [column, cells[j].trim()]));
  });
}

const num = value => /^\d+$/.test(value ?? '') ? Number(value) : null;
const bool = value => value === 'true' ? true : value === 'false' ? false : null;
const list = value => value?.split('|').map(entry => entry.trim()) ?? [];
const specKeys = new Set([...Object.values(specifications), ...Object.values(optionalSpecifications)].flatMap(Object.keys));

export async function loadCsvRelease(directory) {
  const names = ['types', 'brands', 'items', 'variants', 'compatibility', 'priceBooks', 'prices'];
  const data = Object.fromEntries(await Promise.all(names.map(async name => [
    name, parseCsv((await readFile(resolve(directory, name + '.csv'), 'utf8')).replace(/^\uFEFF/, ''), name + '.csv'),
  ])));
  const fields = new Map(data.items.map(item => [item.id, { ...specifications[item.kind], ...optionalSpecifications[item.kind] } ]));
  for (const group of ['types', 'brands', 'items', 'variants']) {
    data[group].forEach(row => { row.sortOrder = num(row.sortOrder); });
  }
  data.items.forEach(row => {
    row.typeId ||= null;
    row.active = bool(row.active);
  });
  data.variants = data.variants.map(({ sku, itemId, name, unit, active, sortOrder, referenceOnly, ...rest }) => {
    const schema = fields.get(itemId) ?? {};
    const spec = Object.fromEntries(Object.entries(rest).filter(([key, value]) => specKeys.has(key) && value !== '')
      .map(([key, value]) => [key, { integer: num, moduleLimit: num, boolean: bool, modes: list }[schema[key]]?.(value) ?? value]));
    return { sku, itemId, name, unit, active: bool(active), sortOrder, spec, ...(referenceOnly ? { referenceOnly: bool(referenceOnly) } : {}) };
  });
  data.priceBooks.forEach(row => {
    row.priority = num(row.priority);
    row.roles = list(row.roles);
  });
  data.prices.forEach(row => {
    row.unitPriceFen = num(row.unitPriceFen);
    row.taxBps = num(row.taxBps);
    row.endAt ||= null;
  });
  data.rules = JSON.parse(await readFile(resolve(directory, 'rules.json'), 'utf8'));
  return data;
}

async function main() {
  const [directory, action = 'check', channel = 'demo'] = process.argv.slice(2);
  if (!directory || !['check', 'preflight', 'publish'].includes(action) || !['demo', 'production'].includes(channel)) {
    throw new Error('用法：node scripts/quote-import.mjs <目录> [check|preflight|publish] [demo|production]');
  }
  const { document, issues } = validateRelease(await loadCsvRelease(directory));
  if (issues.length) throw new Error(JSON.stringify({ issues }, null, 2));
  if (action === 'check') {
    console.log(JSON.stringify({ valid: true, variants: document.variants.length, prices: document.prices.length }));
    return;
  }
  const token = process.env.QUOTE_ADMIN_TOKEN;
  if (!token) throw new Error('缺少 QUOTE_ADMIN_TOKEN');
  const request = async (path, body) => {
    const response = await fetch('https://led.dazit.top/api/v1/quote/admin/' + path + '?channel=' + channel, {
      method: 'POST', headers: { Authorization: 'Bearer ' + token, 'Content-Type': 'application/json' },
      body: JSON.stringify(body), signal: AbortSignal.timeout(20000),
    });
    const payload = await response.json();
    if (!response.ok) throw new Error(JSON.stringify(payload, null, 2));
    return payload;
  };
  const check = await request('preflight', { document });
  const result = action === 'publish' ? await request('releases', { document, baseVersion: check.baseVersion }) : check;
  console.log(JSON.stringify(result, null, 2));
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
