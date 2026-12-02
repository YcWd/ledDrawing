export async function onRequest({ request, env }) {
  try {
    return await env.LED_API.fetch(request);
  } catch {
    return Response.json({ error: { code: 'API_UNAVAILABLE' } }, {
      status: 503,
      headers: { 'Cache-Control': 'no-store' },
    });
  }
}
