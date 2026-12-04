import { signLicense, type LicenseGrant } from '../_shared/license_signer.ts';

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const response = (status: number, body: object) => new Response(JSON.stringify(body), {
  status, headers: {'Content-Type': 'application/json', 'Cache-Control': 'no-store'},
});

Deno.serve(async (req) => {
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
    // Auth verifies the bearer token, not a client-supplied user ID.
    const auth = await fetch(`${url}/auth/v1/user`, {signal, headers: {apikey: anonKey, Authorization: authorization}});
    if (auth.status >= 500 || auth.status === 429) return response(503, {error: 'ACTIVATION_UNAVAILABLE'});
    if (!auth.ok) return response(401, {error: 'UNAUTHORIZED'});
    const user = await auth.json();
    if (!uuid.test(user.id) || user.is_anonymous !== true) return response(403, {error: 'INVALID_IDENTITY'});
    const reader = req.body?.getReader();
    if (!reader) return response(400, {error: 'INVALID_REQUEST'});
    let size = 0;
    const decoder = new TextDecoder('utf-8', {fatal: true});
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
    // Recover profile for an already activated installation without consuming another code.
    const headers = {apikey: serviceKey, Authorization: `Bearer ${serviceKey}`};
    const profile = async (shopId: string) => {
      const res = await fetch(`${url}/rest/v1/shops?select=id,name,owner_name,phone,address&id=eq.${shopId}&status=eq.active`, {signal, headers});
      if (!res.ok) throw new Error('Profile unavailable');
      const rows = await res.json();
      if (!Array.isArray(rows) || rows.length !== 1) throw new Error('Profile unavailable');
      return rows[0];
    };
    if (body?.action === 'shop_profile') {
      if (typeof body.installation_id !== 'string' || !uuid.test(body.installation_id)) {
        return response(400, {error: 'INVALID_REQUEST'});
      }
      const res = await fetch(`${url}/rest/v1/shop_devices?select=id,shop_id,device_code&auth_user_id=eq.${user.id}&installation_id=eq.${body.installation_id}&status=eq.active`, {signal, headers});
      if (!res.ok) return response(503, {error: 'ACTIVATION_UNAVAILABLE'});
      const rows = await res.json();
      if (!Array.isArray(rows) || rows.length !== 1) return response(403, {error: 'ACTIVATION_DENIED'});
      const device = rows[0];
      const shop = await profile(device.shop_id);
      return response(200, {shop_id: shop.id, device_id: device.id, device_code: device.device_code,
        shop_name: shop.name, owner_name: shop.owner_name, phone: shop.phone, address: shop.address});
    }
    if (!body || typeof body !== 'object' || typeof body.activation_code !== 'string' ||
        typeof body.installation_id !== 'string' || !uuid.test(body.installation_id) ||
        typeof body.device_name !== 'string' || !body.device_name.trim() || body.device_name.length > 100 ||
        !['android','windows'].includes(body.platform) ||
        (body.app_version != null && (typeof body.app_version !== 'string' || body.app_version.length > 40))) {
      return response(400, {error: 'INVALID_REQUEST'});
    }
    const code = body.activation_code.trim().toUpperCase();
    if (!/^[A-Z2-9]{12}$/.test(code)) return response(400, {error: 'INVALID_REQUEST'});
    const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(code));
    const hash = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2,'0')).join('');
    // Check signing key before consuming an activation code.
    await crypto.subtle.importKey('pkcs8', Uint8Array.from(atob(privateKey), c => c.charCodeAt(0)), 'Ed25519', false, ['sign']);
    const rpc = await fetch(`${url}/rest/v1/rpc/activate_shop_device`, {
      signal, method: 'POST', headers: {apikey: serviceKey, Authorization: `Bearer ${serviceKey}`, 'Content-Type': 'application/json'},
      body: JSON.stringify({p_auth_user_id: user.id, p_installation_id: body.installation_id, p_code_hash: hash,
        p_device_name: body.device_name.trim(), p_platform: body.platform, p_app_version: body.app_version ?? null}),
    });
    if (!rpc.ok) return response(503, {error: 'ACTIVATION_UNAVAILABLE'});
    const result = await rpc.json();
    if (result.error) return response(result.error === 'RATE_LIMITED' ? 429 : 403, {error: result.error});
    const grant = result.grant as LicenseGrant;
    const signedLicense = await signLicense(grant, privateKey);
    const shop = await profile(grant.shop_id);
    return response(200, {shop_id: grant.shop_id, device_id: grant.device_id, device_code: result.device_code,
      shop_name: shop.name, owner_name: shop.owner_name, phone: shop.phone, address: shop.address,
      signed_license: signedLicense});
  } catch (error) {
    console.error('Activation failed', error instanceof Error ? error.name : 'UnknownError');
    return response(503, {error: 'ACTIVATION_UNAVAILABLE'});
  }
});
