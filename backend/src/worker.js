import { authenticate, logout, renewSession, requireUser } from './accounts.js';
import { projectRequest } from './projects.js';
import { quoteRequest } from './quote/api.js';
import { ApiError, json } from './http.js';

const routes = {
  '/api/v1/health': ['GET', async (_request, { DB }) => {
    try {
      const service = await DB.prepare("SELECT value FROM api_metadata WHERE key = 'service'").first('value');
      if (service === 'led-drawing-api') return json({ status: 'ok', service, version: 'v1' });
    } catch {
      throw new ApiError(503, 'DATABASE_UNAVAILABLE');
    }
    throw new ApiError(503, 'DATABASE_UNAVAILABLE');
  }],
  '/api/v1/auth/register': ['POST', (request, env) => authenticate(request, env, true)],
  '/api/v1/auth/login': ['POST', (request, env) => authenticate(request, env, false)],
  '/api/v1/auth/refresh': ['POST', (request, { DB }) => renewSession(request, DB)],
  '/api/v1/auth/logout': ['POST', (request, { DB }) => logout(request, DB)],
  '/api/v1/me': ['GET', async (request, { DB }) => json({ user: (await requireUser(request, DB)).user })],
};

export default {
  async fetch(request, env) {
    try {
      const url = new URL(request.url);
      if (url.pathname === '/api/v1/projects' || url.pathname.startsWith('/api/v1/projects/')) {
        return await projectRequest(request, url, env);
      }
      if (url.pathname.startsWith('/api/v1/quote/')) return await quoteRequest(request, url, env.DB);
      const route = routes[url.pathname];
      if (!route) throw new ApiError(404, 'NOT_FOUND');
      const [method, handler] = route;
      if (request.method !== method) throw new ApiError(405, 'METHOD_NOT_ALLOWED', { Allow: method });
      return await handler(request, env);
    } catch (error) {
      if (error instanceof ApiError) return json({ error: { code: error.message } }, error.status, error.headers);
      console.error('Unhandled API error', error.name);
      return json({ error: { code: 'INTERNAL_ERROR' } }, 500);
    }
  },
};
