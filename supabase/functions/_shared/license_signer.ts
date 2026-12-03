export type LicenseGrant = {
  shop_id: string;
  device_id: string;
  installation_id: string;
  connectivity_mode: 'offline_only' | 'online_offline';
  revision: number;
  issued_at: string;
  starts_at: string;
  expires_at: string | null;
  plan_type?: 'monthly' | 'lifetime';
  grace_period_days: 7;
};

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const encode = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes));
const decode = (value: string) => Uint8Array.from(atob(value), c => c.charCodeAt(0));

// Only call with a grant issued by the authorized database transaction.
export async function signLicense(grant: LicenseGrant, privateKeyBase64: string): Promise<string> {
  if (![grant.shop_id, grant.device_id, grant.installation_id].every(id => uuid.test(id)) ||
      !['offline_only', 'online_offline'].includes(grant.connectivity_mode) ||
      !Number.isSafeInteger(grant.revision) || grant.revision < 1 || grant.grace_period_days !== 7) {
    throw new Error('Invalid license grant');
  }
  const issued = new Date(grant.issued_at);
  const starts = new Date(grant.starts_at);
  if (grant.plan_type !== undefined && !['monthly', 'lifetime'].includes(grant.plan_type)) {
    throw new Error('Invalid subscription plan');
  }
  const lifetime = grant.plan_type === 'lifetime';
  const expires = grant.expires_at === null ? null : new Date(grant.expires_at);
  if (!(issued >= starts) || (lifetime ? expires !== null : !(expires && expires > starts && issued.getTime() < expires.getTime() + 7 * 86400000))) throw new Error('Invalid license dates');
  const payload = new TextEncoder().encode(JSON.stringify({
    version: lifetime ? 2 : 1,
    ...(lifetime ? {plan_type: 'lifetime'} : {}),
    revision: grant.revision,
    shop_id: grant.shop_id,
    device_id: grant.device_id,
    installation_id: grant.installation_id,
    connectivity_mode: grant.connectivity_mode,
    issued_at: issued.toISOString(),
    starts_at: starts.toISOString(),
    expires_at: expires?.toISOString() ?? null,
    grace_period_days: 7,
  }));
  const key = await crypto.subtle.importKey('pkcs8', decode(privateKeyBase64), 'Ed25519', false, ['sign']);
  const signature = await crypto.subtle.sign('Ed25519', key, payload);
  return JSON.stringify({payload: encode(payload), signature: encode(new Uint8Array(signature))});
}
