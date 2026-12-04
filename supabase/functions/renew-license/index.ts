import { signLicense, type LicenseGrant } from '../_shared/license_signer.ts';

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const response = (status: number, body: object) => new Response(JSON.stringify(body), {
  status, headers: {'Content-Type': 'application/json', 'Cache-Control': 'no-store'},
});

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return response(405, {error: 'METHOD_NOT_ALLOWED'});
  const authorization = req.headers.get('Authorization');
  if (!authorization?.startsWith('Bearer ')) return response(401, {error: 'UNAUTHORIZED'});
  const url = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const privateKey = Deno.env.get('LICENSE_PRIVATE_KEY');
  if (!url || !anonKey || !serviceKey || !privateKey) return response(503, {error: 'SERVER_NOT_READY'});
  try {
    const signal = AbortSignal.timeout(8_000);
    const auth = await fetch(`${url}/auth/v1/user`, {signal, headers: {apikey: anonKey, Authorization: authorization}});
    if (auth.status >= 500 || auth.status === 429) return response(503, {error: 'RENEWAL_UNAVAILABLE'});
    if (!auth.ok) return response(401, {error: 'UNAUTHORIZED'});
    const user = await auth.json();
    if (!uuid.test(user.id) || user.is_anonymous !== true) return response(403, {error: 'INVALID_IDENTITY'});
    const reader = req.body?.getReader();
    if (!reader) return response(400, {error: 'INVALID_REQUEST'});
    const decoder = new TextDecoder('utf-8', {fatal: true});
    let size = 0;
    let raw = '';
    while (true) {
      const {done, value} = await reader.read();
      if (done) break;
      size += value.byteLength;
      if (size > 4096) { await reader.cancel(); return response(413, {error: 'INVALID_REQUEST'}); }
      raw += decoder.decode(value, {stream: true});
    }
    raw += decoder.decode();
    let body;
    try { body = JSON.parse(raw); } catch { return response(400, {error: 'INVALID_REQUEST'}); }
    if (!body || typeof body.installation_id !== 'string' || !uuid.test(body.installation_id)) {
      return response(400, {error: 'INVALID_REQUEST'});
    }
    await crypto.subtle.importKey('pkcs8', Uint8Array.from(atob(privateKey), c => c.charCodeAt(0)), 'Ed25519', false, ['sign']);
    const rpc = await fetch(`${url}/rest/v1/rpc/request_device_license_renewal`, {
      signal, method: 'POST', headers: {apikey: serviceKey, Authorization: `Bearer ${serviceKey}`, 'Content-Type': 'application/json'},
      body: JSON.stringify({p_auth_user_id: user.id, p_installation_id: body.installation_id}),
    });
    if (!rpc.ok) {
      console.error('Renewal RPC failed', rpc.status);
      return response(503, {error: 'RENEWAL_UNAVAILABLE'});
    }
    const result = await rpc.json();
    // Explicit authenticated business denials must survive client transport
    // error decoding. Authentication and infrastructure errors remain non-2xx.
    if (['DEVICE_NOT_FOUND', 'SHOP_INACTIVE', 'SUBSCRIPTION_REQUIRED'].includes(result.error)) {
      return response(200, {access_denied: true, error: result.error});
    }
    if (result.error) return response(result.error === 'RATE_LIMITED' ? 429 : 403, {error: result.error});
    const signedLicense = await signLicense(result.grant as LicenseGrant, privateKey);
    return response(200, {signed_license: signedLicense});
  } catch (error) {
    console.error('Renewal failed', error instanceof Error ? error.name : 'UnknownError');
    return response(503, {error: 'RENEWAL_UNAVAILABLE'});
  }
});
