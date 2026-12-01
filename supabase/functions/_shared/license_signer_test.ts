import { signLicense, type LicenseGrant } from './license_signer.ts';
const keys = await crypto.subtle.generateKey('Ed25519', true, ['sign', 'verify']) as CryptoKeyPair;
const privateKey = btoa(String.fromCharCode(...new Uint8Array(await crypto.subtle.exportKey('pkcs8', keys.privateKey))));
const grant: LicenseGrant = {
  shop_id: '11111111-1111-4111-8111-111111111111',
  device_id: '22222222-2222-4222-8222-222222222222',
  installation_id: '33333333-3333-4333-8333-333333333333',
  connectivity_mode: 'offline_only', revision: 1,
  issued_at: '2026-12-01T00:00:00Z', starts_at: '2026-12-01T00:00:00Z',
  expires_at: '2027-01-01T00:00:00Z', grace_period_days: 7,
};
const envelope = JSON.parse(await signLicense(grant, privateKey));
const bytes = Uint8Array.from(atob(envelope.payload), c => c.charCodeAt(0));
const signature = Uint8Array.from(atob(envelope.signature), c => c.charCodeAt(0));
if (!(await crypto.subtle.verify('Ed25519', keys.publicKey, signature, bytes))) throw new Error('Signature failed');
const payload = JSON.parse(new TextDecoder().decode(bytes));
if (payload.version !== 1 || payload.issued_at !== '2026-12-01T00:00:00.000Z') throw new Error('Format mismatch');
bytes[0] ^= 1;
if (await crypto.subtle.verify('Ed25519', keys.publicKey, signature, bytes)) throw new Error('Tampering accepted');
let rejected = false;
try { await signLicense({...grant, revision: 0}, privateKey); } catch { rejected = true; }
if (!rejected) throw new Error('Invalid revision accepted');
console.log('PASS: signature, payload format, tampering, invalid revision');
