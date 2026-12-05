import { requireUser } from '../accounts.js';
import { ApiError, json, readJson } from '../http.js';
import { choosePrice, keyPattern, modes, validateRelease } from './model.js';
import { calculateQuote } from './calculate.js';
import { quoteWorkbook } from './xlsx.js';

const prefix = '/api/v1/quote/';
const sorted = rows => [...rows].sort((a, b) => a.sortOrder - b.sortOrder ||
  (a.id ?? a.sku).localeCompare(b.id ?? b.sku, 'en'));
const metadata = row => ({
  releaseVersion: row.version, catalogVersion: row.catalog_version,
  priceVersion: row.price_version, rulesVersion: row.rules_version,
});
const hash = async data => Buffer.from(await crypto.subtle.digest('SHA-256',
  new TextEncoder().encode(JSON.stringify(data)))).toString('hex');

async function latest(db, channel) {
  return db.prepare('SELECT * FROM quote_releases WHERE channel = ? ORDER BY sequence DESC LIMIT 1').bind(channel).first();
}

async function publish(request, db, channel, preview) {
  const { user } = await requireUser(request, db, 'quote:publish');
  const input = await readJson(request, 256 * 1024);
  const { document, issues } = validateRelease(input?.document);
  if (issues.length) return json({ error: { code: 'IMPORT_INVALID' }, issues }, 422);
  const { types, brands, items, variants, compatibility, priceBooks, prices, rules } = document;
  const [catalog, price, rule] = await Promise.all([
    hash({ types, brands, items, variants, compatibility }), hash({ priceBooks, prices }), hash(rules),
  ]);
  const contentHash = await hash([catalog, price, rule]);
  const active = await latest(db, channel);
  const baseVersion = active?.version ?? null;
  if (preview) return json({
    channel, baseVersion,
    changes: { catalog: catalog !== active?.catalog_version, prices: price !== active?.price_hash, rules: rule !== active?.rules_hash },
  });
  if (active?.content_hash === contentHash) return json({ channel, ...metadata(active) });
  if (baseVersion !== input.baseVersion) throw new ApiError(409, 'RELEASE_CHANGED');

  const version = crypto.randomUUID();
  const priceVersion = active?.price_hash === price ? active.price_version : crypto.randomUUID();
  const rulesVersion = active?.rules_hash === rule ? active.rules_version : crypto.randomUUID();
  const published = await db.prepare(`
    INSERT INTO quote_releases
      (channel, version, content_hash, price_hash, rules_hash, catalog_version, price_version,
       rules_version, document, published_by, published_at)
    SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
    WHERE (SELECT version FROM quote_releases WHERE channel = ? ORDER BY sequence DESC LIMIT 1) IS ?
    RETURNING version, catalog_version, price_version, rules_version
  `).bind(channel, version, contentHash, price, rule, catalog, priceVersion, rulesVersion,
    JSON.stringify(document), user.id, Date.now(), channel, baseVersion).first();
  if (published) return json({ channel, ...metadata(published) }, 201);
  const winner = await latest(db, channel);
  if (winner?.content_hash === contentHash) return json({ channel, ...metadata(winner) });
  throw new ApiError(409, 'RELEASE_CHANGED');
}

const publicVariant = ({ sku, name, unit, spec, referenceOnly }) => ({ sku, name, unit, spec, ...(referenceOnly ? { referenceOnly } : {}) });

function activeCatalog(doc) {
  const bySku = new Map(doc.variants.filter(row => row.active).map(row => [row.sku, row]));
  const byItem = new Map();
  for (const row of bySku.values()) {
    if (!byItem.has(row.itemId)) byItem.set(row.itemId, []);
    byItem.get(row.itemId).push(row);
  }
  const items = sorted(doc.items.filter(row => row.active && byItem.has(row.id)));
  return { items, byItem, bySku };
}

async function licensedPrice(request, db, doc, sku) {
  const role = (await access(request, db))?.role ?? 'guest';
  if (!doc.priceBooks.some(book => book.roles.includes(role))) return { priceVisibility: 'hidden' };
  const entry = choosePrice(doc, sku, role, new Date().toISOString());
  if (!entry) return { priceVisibility: 'visible', status: 'unpriced', unitPriceFen: null };
  const unitPriceFen = entry.taxBasis === 'inclusive'
    ? Number((BigInt(entry.unitPriceFen) * 10000n + BigInt(Math.floor((10000 + entry.taxBps) / 2))) /
        BigInt(10000 + entry.taxBps))
    : entry.unitPriceFen;
  return { priceVisibility: 'visible', status: 'priced', currency: 'CNY', unitPriceFen, unit: entry.unit };
}

async function access(request, db) {
  return request.headers.has('Authorization') ? (await requireUser(request, db)).user : null;
}

async function previewResult(doc, body, user, versions) {
  const result = calculateQuote(doc, body, user?.role, versions);
  return { ...result, previewId: await hash([body, result, user?.id ?? null]) };
}

async function saveQuote(request, db, channel) {
  const { user } = await requireUser(request, db);
  const key = request.headers.get('Idempotency-Key');
  if (!keyPattern.test(key ?? '')) throw new ApiError(400, 'IDEMPOTENCY_KEY_REQUIRED');
  const body = await readJson(request, 32768);
  const requestHash = await hash([channel, body]);
  const find = () => db.prepare('SELECT result_json, request_hash, price_role, deleted_at FROM quote_snapshots WHERE owner_id = ? AND request_key = ?')
    .bind(user.id, key).first();
  const replay = row => {
    if (row.price_role !== user.role) throw new ApiError(403, 'PRICE_FORBIDDEN');
    if (row.request_hash !== requestHash) throw new ApiError(409, 'IDEMPOTENCY_KEY_REUSED');
    if (row.deleted_at != null) throw new ApiError(404, 'QUOTE_NOT_FOUND');
    return json({ quote: JSON.parse(row.result_json) });
  };
  const prior = await find();
  if (prior) return replay(prior);
  const release = await latest(db, channel);
  if (!release) throw new ApiError(404, 'CATALOG_NOT_PUBLISHED');
  const input = body?.input;
  const versions = { channel, ...metadata(release) };
  if (input?.catalogVersion !== versions.catalogVersion || body.releaseVersion !== versions.releaseVersion) {
    throw new ApiError(409, 'PRICE_CHANGED');
  }
  const doc = JSON.parse(release.document);
  const result = await previewResult(doc, input, user, versions);
  if (result.priceVisibility !== 'visible') throw new ApiError(403, 'PRICE_FORBIDDEN');
  if (result.previewId !== body.previewId) throw new ApiError(409, 'PRICE_CHANGED');
  if (result.status !== 'priced') throw new ApiError(422, 'QUOTE_NOT_READY');

  const projectId = body.projectId ?? null;
  if (projectId !== null && (typeof projectId !== 'string' || !keyPattern.test(projectId) ||
      !await db.prepare('SELECT id FROM projects WHERE owner_id = ? AND id = ?').bind(user.id, projectId).first())) {
    throw new ApiError(404, 'PROJECT_NOT_FOUND');
  }
  const name = body.name;
  if (typeof name !== 'string' || !name.trim() || name.length > 120 ||
      [body.contact, body.phone].some(value => value != null && (typeof value !== 'string' || value.length > 120))) {
    throw new ApiError(400, 'INVALID_QUOTE_DETAILS');
  }
  const now = Date.now();
  const id = crypto.randomUUID();
  const day = new Date(now).toISOString().slice(0, 10).replaceAll('-', '');
  const quote = {
    id, number: `LED-${day}-${id.replaceAll('-', '').toUpperCase()}`, name: name.trim(),
    contact: body.contact ?? null, phone: body.phone ?? null, projectId,
    createdAt: now, validUntil: new Date(now + result.validityDays * 86400000).toISOString().slice(0, 10),
    result, input,
  };
  const inserted = await db.prepare(`
    INSERT INTO quote_snapshots
      (id, owner_id, project_id, request_key, release_sequence, input_json, result_json, created_at, request_hash, price_role)
    SELECT ?, ?, ?, ?, ?, ?, ?, ?, ?, ?
    WHERE (SELECT sequence FROM quote_releases WHERE channel = ? ORDER BY sequence DESC LIMIT 1) = ?
    ON CONFLICT(owner_id, request_key) DO NOTHING RETURNING id
  `).bind(id, user.id, projectId, key, release.sequence, JSON.stringify(input), JSON.stringify(quote), now,
    requestHash, user.role, channel, release.sequence).first();
  if (inserted) return json({ quote }, 201);
  const winner = await find();
  if (winner) return replay(winner);
  throw new ApiError(409, 'PRICE_CHANGED');
}

async function listQuotes(request, db, channel) {
  const { user } = await requireUser(request, db);
  const { results } = await db.prepare(`
    SELECT q.id, json_extract(q.result_json, '$.name') AS name,
           q.created_at AS createdAt, q.pinned_at AS pinnedAt
    FROM quote_snapshots q JOIN quote_releases r ON r.sequence = q.release_sequence
    WHERE q.owner_id = ? AND q.price_role = ? AND q.deleted_at IS NULL AND r.channel = ?
    ORDER BY q.pinned_at DESC, q.created_at DESC, q.id DESC
  `).bind(user.id, user.role, channel).all();
  return json({ quotes: results });
}

async function updateQuote(request, db, id, action) {
  const { user } = await requireUser(request, db);
  const field = action === 'delete' ? 'deleted_at' : 'pinned_at';
  const value = action === 'unpin' ? null : Date.now();
  const row = await db.prepare(`
    UPDATE quote_snapshots SET ${field} = ?
    WHERE id = ? AND owner_id = ? AND price_role = ? AND deleted_at IS NULL
    RETURNING id, pinned_at AS pinnedAt
  `).bind(value, id, user.id, user.role).first();
  if (!row) throw new ApiError(404, 'QUOTE_NOT_FOUND');
  return json(row);
}

async function readQuote(request, db, match, format) {
  const { user } = await requireUser(request, db);
  const row = await db.prepare(`
    SELECT q.result_json, q.price_role FROM quote_snapshots q
    WHERE q.owner_id = ? AND q.id = ? AND q.deleted_at IS NULL
  `).bind(user.id, match[1]).first();
  if (!row) throw new ApiError(404, 'QUOTE_NOT_FOUND');
  if (row.price_role !== user.role) {
    throw new ApiError(403, 'PRICE_FORBIDDEN');
  }
  const quote = JSON.parse(row.result_json);
  if (!match[2]) return json({ quote });
  if (format !== 'xlsx') throw new ApiError(400, 'INVALID_EXPORT_FORMAT');
  const name = quote.name.replace(/[\\/:*?"<>|\p{Cc}]/gu, '_');
  return new Response(quoteWorkbook(quote), { headers: {
    'Content-Type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'Content-Disposition': `attachment; filename="${quote.number}.xlsx"; filename*=UTF-8''${encodeURIComponent(name + '-' + quote.number + '.xlsx').replace(/['()*]/g, char => '%' + char.charCodeAt(0).toString(16))}`,
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
  } });
}

export async function quoteRequest(request, url, db) {
  const route = url.pathname.slice(prefix.length);
  const variantMatch = /^items\/([a-zA-Z0-9_-]{1,64})\/variants$/.exec(route);
  const priceMatch = /^prices\/([a-zA-Z0-9_-]{1,64})$/.exec(route);
  const quoteMatch = /^quotes\/([a-f0-9-]{36})(\/export)?$/.exec(route);
  const actionMatch = /^quotes\/([a-f0-9-]{36})\/(pin|unpin|delete)$/.exec(route);
  if (!['catalog', 'models', 'preview', 'quotes', 'admin/preflight', 'admin/releases'].includes(route) &&
      !variantMatch && !priceMatch && !quoteMatch && !actionMatch) throw new ApiError(404, 'NOT_FOUND');

  const methods = route === 'quotes' ? ['GET', 'POST']
    : actionMatch || ['preview', 'admin/preflight', 'admin/releases'].includes(route) ? ['POST'] : ['GET'];
  if (!methods.includes(request.method)) {
    throw new ApiError(405, 'METHOD_NOT_ALLOWED', { Allow: methods.join(', ') });
  }
  const channel = url.searchParams.get('channel') ?? 'production';
  if (!['production', 'demo'].includes(channel)) throw new ApiError(400, 'INVALID_CHANNEL');
  if (quoteMatch) return readQuote(request, db, quoteMatch, url.searchParams.get('format'));
  if (actionMatch) return updateQuote(request, db, actionMatch[1], actionMatch[2]);
  if (route === 'quotes') {
    return request.method === 'GET' ? listQuotes(request, db, channel) : saveQuote(request, db, channel);
  }
  if (route.startsWith('admin/')) return publish(request, db, channel, route === 'admin/preflight');
  const release = await latest(db, channel);
  if (!release) throw new ApiError(404, 'CATALOG_NOT_PUBLISHED');

  const doc = JSON.parse(release.document);
  const versions = { channel, ...metadata(release) };
  const { items, byItem, bySku } = activeCatalog(doc);
  const itemIndex = new Map(items.map(item => [item.id, item]));
  const itemForSku = sku => itemIndex.get(bySku.get(sku)?.itemId);
  const validSku = sku => itemForSku(sku) !== undefined;
  const withVariants = item => ({ ...item, variants: sorted(byItem.get(item.id)).map(publicVariant) });

  if (route === 'catalog') {
    const visibleBrands = new Set(items.map(item => item.brandId));
    const includeVariants = url.searchParams.get('include') === 'variants';
    const options = items.filter(item => item.kind !== 'module' && item.kind !== 'accessory');
    return json({
      ...versions,
      types: sorted(doc.types),
      brands: sorted(doc.brands.filter(brand => visibleBrands.has(brand.id))),
      moduleBrandIds: Object.fromEntries(doc.types.map(type => [
        type.id, [...new Set(items.filter(item => item.kind === 'module' && item.typeId === type.id)
          .map(item => item.brandId))],
      ])),
      controlModes: modes,
      loadTiers: [4, 6, 8, 10],
      options: includeVariants ? options.map(withVariants) : options,
      ...(includeVariants ? { models: items.filter(item => item.kind === 'module').map(withVariants) } : {}),
      defaults: {
        typeId: doc.rules.defaultTypeId, controlMode: doc.rules.controlMode, loadTier: doc.rules.loadTier,
        skus: doc.rules.defaultSkus, accessories: doc.rules.accessories,
        structure: 'own', cabinet: 'own', distribution: 'own',
        spareBps: doc.rules.spareBps, taxBps: doc.rules.taxBps, validityDays: doc.rules.validityDays,
      },
    });
  }
  if (route === 'models') {
    const typeId = url.searchParams.get('typeId');
    const brandId = url.searchParams.get('brandId');
    if (!doc.types.some(type => type.id === typeId) ||
        (brandId && !doc.brands.some(brand => brand.id === brandId))) {
      throw new ApiError(400, 'INVALID_FILTER');
    }
    const models = items.filter(item => item.kind === 'module' && item.typeId === typeId &&
      (!brandId || item.brandId === brandId));
    return json({ ...versions, models: models.map(withVariants) });
  }
  if (variantMatch) {
    const item = items.find(item => item.id === variantMatch[1]);
    if (!item) throw new ApiError(404, 'ITEM_UNAVAILABLE');
    return json({ ...versions, itemId: item.id, variants: sorted(byItem.get(item.id)).map(publicVariant) });
  }
  if (priceMatch) {
    if (!validSku(priceMatch[1])) throw new ApiError(404, 'VARIANT_UNAVAILABLE');
    return json({ ...versions, sku: priceMatch[1], ...await licensedPrice(request, db, doc, priceMatch[1]) });
  }

  const body = await readJson(request, 32768);
  if (body?.catalogVersion !== release.catalog_version) throw new ApiError(409, 'CATALOG_CHANGED');
  return json(await previewResult(doc, body, await access(request, db), versions));
}
