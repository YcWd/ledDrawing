import { requireUser } from './accounts.js';
import { ApiError, json } from './http.js';

const prefix = '/api/v1/projects';
const projectId = /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/;
const maxBytes = 8 * 1024 * 1024;
const columns = 'id, name, format_version, file_version, updated_at';

function metadata(row) {
  return {
    id: row.id, name: row.name, formatVersion: row.format_version,
    fileVersion: row.file_version, updatedAt: row.updated_at,
  };
}

async function readFile(request) {
  if (request.headers.get('Content-Type') !== 'application/octet-stream') {
    throw new ApiError(415, 'BINARY_REQUIRED');
  }
  if (Number(request.headers.get('Content-Length')) > maxBytes) throw new ApiError(413, 'PROJECT_TOO_LARGE');
  if (!request.body) throw new ApiError(400, 'EMPTY_PROJECT');
  const reader = request.body.getReader();
  const chunks = [];
  let size = 0;
  try {
    for (let chunk = await reader.read(); !chunk.done; chunk = await reader.read()) {
      size += chunk.value.byteLength;
      if (size > maxBytes) {
        await reader.cancel().catch(() => {});
        throw new ApiError(413, 'PROJECT_TOO_LARGE');
      }
      chunks.push(chunk.value);
    }
  } finally {
    reader.releaseLock();
  }
  if (!size) throw new ApiError(400, 'EMPTY_PROJECT');
  const file = new Uint8Array(size);
  let offset = 0;
  for (const chunk of chunks) {
    file.set(chunk, offset);
    offset += chunk.byteLength;
  }
  return file;
}

function readMetadata(headers) {
  let name;
  try {
    name = decodeURIComponent(headers.get('X-Project-Name') ?? '').trim();
  } catch {
    throw new ApiError(400, 'INVALID_PROJECT_METADATA');
  }
  const format = headers.get('X-Project-Format') ?? '';
  const base = headers.get('X-Project-Base-Version') ?? '';
  if (!name || [...name].length > 120 || /[\u0000-\u001f\u007f]/.test(name) ||
      !/^[1-9]\d{0,8}$/.test(format) || !/^(?:0|[1-9]\d{0,8})$/.test(base)) {
    throw new ApiError(400, 'INVALID_PROJECT_METADATA');
  }
  return { name, formatVersion: Number(format), baseVersion: Number(base) };
}

async function saveProject(request, env, owner, id, current) {
  const { name, formatVersion, baseVersion } = readMetadata(request.headers);
  if (!current && baseVersion !== 0) throw new ApiError(404, 'PROJECT_NOT_FOUND');
  const version = current?.file_version ?? 0;
  if (baseVersion < version - 1 || baseVersion > version) throw new ApiError(409, 'PROJECT_VERSION_CONFLICT');

  const file = await readFile(request);
  const hash = Buffer.from(await crypto.subtle.digest('SHA-256', file)).toString('hex');
  const fingerprint = JSON.stringify([name, formatVersion, hash]);
  const nextVersion = baseVersion + 1;
  if (version === nextVersion) {
    if (current.fingerprint === fingerprint) return json({ project: metadata(current) });
    throw new ApiError(409, 'PROJECT_VERSION_CONFLICT');
  }

  const key = `${owner}/${id}/${crypto.randomUUID()}`;
  try {
    await env.PROJECT_FILES.put(key, file);
  } catch {
    throw new ApiError(503, 'PROJECT_STORAGE_UNAVAILABLE');
  }

  const now = Date.now();
  // A database error can have an ambiguous outcome. Keep the object in that case.
  const saved = await env.DB.prepare(`
    INSERT INTO projects (owner_id, id, name, format_version, file_version, object_key, fingerprint, updated_at)
    SELECT ?, ?, ?, ?, ?, ?, ?, ?
    WHERE ? = 0 OR EXISTS (SELECT 1 FROM projects WHERE owner_id = ? AND id = ?)
    ON CONFLICT(owner_id, id) DO UPDATE SET name = excluded.name,
      format_version = excluded.format_version, file_version = excluded.file_version,
      object_key = excluded.object_key, fingerprint = excluded.fingerprint, updated_at = excluded.updated_at
    WHERE projects.file_version = ?
    RETURNING ${columns}
  `).bind(owner, id, name, formatVersion, nextVersion, key, fingerprint, now, baseVersion, owner, id, baseVersion).first();
  if (saved) return json({ project: metadata(saved) }, baseVersion === 0 ? 201 : 200);

  await env.PROJECT_FILES.delete(key).catch(() => {});
  const winner = await lookup(env.DB, owner, id);
  if (winner?.file_version === nextVersion && winner.fingerprint === fingerprint) {
    return json({ project: metadata(winner) });
  }
  throw new ApiError(409, 'PROJECT_VERSION_CONFLICT');
}

function lookup(db, owner, id) {
  return db.prepare(`SELECT ${columns}, object_key, fingerprint FROM projects WHERE owner_id = ? AND id = ?`)
    .bind(owner, id).first();
}

export async function projectRequest(request, url, env) {
  const id = url.pathname.slice(prefix.length + 1);
  const list = url.pathname === prefix;
  if (!list && !projectId.test(id)) throw new ApiError(404, 'NOT_FOUND');
  const allow = list ? ['GET'] : ['GET', 'PUT'];
  if (!allow.includes(request.method)) throw new ApiError(405, 'METHOD_NOT_ALLOWED', { Allow: allow.join(', ') });
  const { user } = await requireUser(request, env.DB);
  if (list) {
    const after = url.searchParams.get('after');
    if (after !== null && !projectId.test(after)) throw new ApiError(400, 'INVALID_CURSOR');
    const { results } = await env.DB.prepare(`
      SELECT ${columns} FROM projects WHERE owner_id = ? AND id > ? ORDER BY id LIMIT 51
    `).bind(user.id, after ?? '').all();
    const projects = results.slice(0, 50).map(metadata);
    return json({ projects, nextCursor: results.length > 50 ? projects.at(-1).id : null });
  }

  const current = await lookup(env.DB, user.id, id);
  if (request.method === 'PUT') return saveProject(request, env, user.id, id, current);
  if (!current) throw new ApiError(404, 'PROJECT_NOT_FOUND');
  let object;
  try {
    object = await env.PROJECT_FILES.get(current.object_key);
  } catch {
    throw new ApiError(503, 'PROJECT_STORAGE_UNAVAILABLE');
  }
  if (!object) throw new ApiError(503, 'PROJECT_STORAGE_UNAVAILABLE');
  return new Response(object.body, { headers: {
    'Content-Type': 'application/octet-stream',
    'Cache-Control': 'no-store',
    'X-Content-Type-Options': 'nosniff',
    'X-Project-Name': encodeURIComponent(current.name),
    'X-Project-Format': String(current.format_version),
    'X-Project-File-Version': String(current.file_version),
  } });
}
