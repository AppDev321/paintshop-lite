import { signLicense, type LicenseGrant } from '../_shared/license_signer.ts';

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, apikey, content-type, x-client-info',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
function response(status: number, body: object) {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      ...cors,
      'Content-Type': 'application/json',
      'Cache-Control': 'no-store',
    },
  });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors });
  if (req.method !== 'POST') {
    return response(405, { error: 'METHOD_NOT_ALLOWED' });
  }

  const authorization = req.headers.get('Authorization');

  if (!authorization?.startsWith('Bearer ')) {
    return response(401, { error: 'UNAUTHORIZED' });
  }

  const url = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const privateKey = Deno.env.get('LICENSE_PRIVATE_KEY');

  if (!url || !anonKey || !serviceKey || !privateKey) {
    return response(503, { error: 'SERVER_NOT_READY' });
  }

  try {
    const signal = AbortSignal.timeout(8_000);
    const auth = await fetch(`${url}/auth/v1/user`, {
      signal,
      headers: {
        apikey: anonKey,
        Authorization: authorization,
      },
    });

    if (auth.status >= 500 || auth.status === 429) {
      return response(503, { error: 'ISSUANCE_UNAVAILABLE' });
    }
    if (!auth.ok) {
      return response(401, { error: 'UNAUTHORIZED' });
    }

    const user = await auth.json();

    if (!uuid.test(user.id) || user.is_anonymous !== false) {
      return response(403, { error: 'ADMIN_REQUIRED' });
    }

    const token = authorization.slice(7);
    const parts = token.split('.');

    if (parts.length !== 3) {
      return response(401, { error: 'UNAUTHORIZED' });
    }

    // Decode claims only after Supabase validates the same token.
    const encoded = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    const claims = JSON.parse(
      atob(encoded.padEnd(Math.ceil(encoded.length / 4) * 4, '=')),
    );

    if (claims.sub !== user.id || claims.aal !== 'aal2') {
      return response(403, { error: 'MFA_REQUIRED' });
    }

    const reader = req.body?.getReader();

    if (!reader) {
      return response(400, { error: 'INVALID_REQUEST' });
    }

    const decoder = new TextDecoder('utf-8', { fatal: true });
    let raw = '';
    let size = 0;

    while (true) {
      const { done, value } = await reader.read();

      if (done) break;

      size += value.byteLength;

      if (size > 4096) {
        await reader.cancel();
        return response(413, { error: 'INVALID_REQUEST' });
      }

      raw += decoder.decode(value, { stream: true });
    }

    raw += decoder.decode();

    let body;

    try {
      body = JSON.parse(raw);
    } catch {
      return response(400, { error: 'INVALID_REQUEST' });
    }

    if (
      typeof body?.device_id !== 'string' ||
      !uuid.test(body.device_id)
    ) {
      return response(400, { error: 'INVALID_REQUEST' });
    }

    await crypto.subtle.importKey(
      'pkcs8',
      Uint8Array.from(atob(privateKey), c => c.charCodeAt(0)),
      'Ed25519',
      false,
      ['sign'],
    );

    const rpc = await fetch(
      `${url}/rest/v1/rpc/issue_offline_license`,
      {
        signal,
        method: 'POST',
        headers: {
          apikey: serviceKey,
          Authorization: `Bearer ${serviceKey}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          p_admin_user_id: user.id,
          p_device_id: body.device_id,
        }),
      },
    );

    if (!rpc.ok) {
      return response(503, { error: 'ISSUANCE_UNAVAILABLE' });
    }

    const result = await rpc.json();

    if (result.error) {
      return response(403, { error: result.error });
    }

    const grant = result.grant as LicenseGrant;
    const license = await signLicense(grant, privateKey);

    return new Response(license, {
      status: 200,
      headers: {
        ...cors,
        'Content-Type': 'application/octet-stream',
        'Content-Disposition':
          `attachment; filename="paintshop-${grant.device_id}-r${grant.revision}.license"`,
        'Cache-Control': 'no-store',
      },
    });
  } catch (error) {
    console.error('License issuance failed', error instanceof Error ? error.name : 'UnknownError');
    return response(503, { error: 'ISSUANCE_UNAVAILABLE' });
  }
});