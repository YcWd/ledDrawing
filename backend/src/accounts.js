import { timingSafeEqual } from 'node:crypto';
import { ApiError, json, readJson } from './http.js';

const day = 86400000;
const encoder = new TextEncoder();
const hex = bytes => Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('');
const randomBytes = () => crypto.getRandomValues(new Uint8Array(32));
const tokenHash = async token => hex(new Uint8Array(await crypto.subtle.digest('SHA-256', encoder.encode(token))));

async function passwordHash(password, salt) {
  const key = await crypto.subtle.importKey('raw', encoder.encode(password), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits({
    name: 'PBKDF2', hash: 'SHA-256', iterations: 100000, salt: encoder.encode(salt),
  }, key, 256);
  return new Uint8Array(bits);
}

function profile(user) {
  const permissions = ['profile:read'];
  if (user.role === 'admin') permissions.push('users:manage', 'quote:publish');
  return { id: user.id, username: user.username, role: user.role, permissions };
}

export async function requireUser(request, db, permission = 'profile:read') {
  const token = /^Bearer ([a-f0-9]{64})$/i.exec(request.headers.get('Authorization') ?? '')?.[1];
  if (!token) throw new ApiError(401, 'UNAUTHENTICATED', { 'WWW-Authenticate': 'Bearer' });
  const hash = await tokenHash(token);
  const now = Date.now();
  const row = await db.prepare(`
    SELECT users.id, users.username, users.role, sessions.id AS session_id, sessions.absolute_expires_at
    FROM sessions JOIN users ON users.id = sessions.user_id
    WHERE token_hash = ? AND expires_at > ? AND absolute_expires_at > ?
  `).bind(hash, now, now).first();
  if (!row) throw new ApiError(401, 'UNAUTHENTICATED', { 'WWW-Authenticate': 'Bearer' });
  const user = profile(row);
  if (!user.permissions.includes(permission)) throw new ApiError(403, 'FORBIDDEN');
  return { user, hash, sessionId: row.session_id, absoluteExpiresAt: row.absolute_expires_at };
}

export async function authenticate(request, env, register) {
  const body = await readJson(request);
  const username = typeof body?.username === 'string' ? body.username.trim().toLowerCase() : '';
  const password = body?.password;
  if (!/^[a-z0-9_]{3,32}$/.test(username) || typeof password !== 'string' ||
      password.length < 12 || encoder.encode(password).length > 256) {
    throw new ApiError(400, 'INVALID_CREDENTIAL_FORMAT');
  }

  const ip = request.headers.get('CF-Connecting-IP') ?? 'unknown';
  for (const key of [`ip:${ip}`, `username:${username}`]) {
    if (!(await env.AUTH_LIMIT.limit({ key })).success) {
      throw new ApiError(429, 'RATE_LIMITED', { 'Retry-After': '60' });
    }
  }

  const db = env.DB;
  const token = hex(randomBytes());
  const hash = await tokenHash(token);
  const now = Date.now();
  const sessionId = crypto.randomUUID();
  const expiresAt = now + day;
  const absoluteExpiresAt = now + 30 * day;
  if (register) {
    const user = { id: crypto.randomUUID(), username, role: 'member' };
    const salt = hex(randomBytes());
    const digest = hex(await passwordHash(password, salt));
    const [created] = await db.batch([
      db.prepare(`INSERT INTO users (id, username, salt, password_hash) VALUES (?, ?, ?, ?)
        ON CONFLICT(username) DO NOTHING RETURNING id`).bind(user.id, username, salt, digest),
      db.prepare(`INSERT INTO sessions SELECT ?, ?, id, ?, ? FROM users WHERE id = ?`)
        .bind(sessionId, hash, expiresAt, absoluteExpiresAt, user.id),
    ]);
    if (created.results.length === 0) throw new ApiError(409, 'USERNAME_TAKEN');
    return json({ user: profile(user), token, expiresAt }, 201);
  }

  const user = await db.prepare('SELECT * FROM users WHERE username = ?').bind(username).first();
  const digest = await passwordHash(password, user?.salt ?? '0'.repeat(64));
  const expected = Uint8Array.from((user?.password_hash ?? '0'.repeat(64)).match(/../g), byte => parseInt(byte, 16));
  const matches = timingSafeEqual(digest, expected);
  if (!matches || !user) throw new ApiError(401, 'INVALID_CREDENTIALS');
  await db.batch([
    db.prepare('DELETE FROM sessions WHERE user_id = ? AND expires_at <= ?').bind(user.id, now),
    db.prepare('INSERT INTO sessions VALUES (?, ?, ?, ?, ?)').bind(sessionId, hash, user.id, expiresAt, absoluteExpiresAt),
  ]);
  return json({ user: profile(user), token, expiresAt });
}

export async function renewSession(request, db) {
  const { hash, absoluteExpiresAt } = await requireUser(request, db);
  const token = hex(randomBytes());
  const replacement = await tokenHash(token);
  const now = Date.now();
  const expiresAt = Math.min(now + day, absoluteExpiresAt);
  const updated = await db.prepare(`
    UPDATE sessions SET token_hash = ?, expires_at = ?
    WHERE token_hash = ? AND expires_at > ? AND absolute_expires_at > ?
    RETURNING expires_at
  `).bind(replacement, expiresAt, hash, now, now).first();
  if (!updated) throw new ApiError(401, 'UNAUTHENTICATED', { 'WWW-Authenticate': 'Bearer' });
  return json({ token, expiresAt });
}

export async function logout(request, db) {
  const { sessionId } = await requireUser(request, db);
  await db.prepare('DELETE FROM sessions WHERE id = ?').bind(sessionId).run();
  return new Response(null, { status: 204, headers: { 'Cache-Control': 'no-store' } });
}
