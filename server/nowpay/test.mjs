import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { createInMemoryMockStore, signAlipayParams, verifyAlipaySignature } from './lib/alipay-nowpay.mjs';
import { createNowPayHandler } from './lib/router.mjs';

// 1. Test RSA2 signing & verification round-trip
const { privateKey, publicKey } = crypto.generateKeyPairSync('rsa', {
  modulusLength: 2048,
  publicKeyEncoding: { type: 'spki', format: 'pem' },
  privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
});
const sig = signAlipayParams({ app_id: '2026000000000001', method: 'alipay.aipay.nowpaydirect.charge.query', biz_content: '{"out_product_id":"np_d_test"}' }, privateKey);
assert.ok(sig.length > 100, 'RSA2 signature should be non-empty base64');

const mockPayload = '{"out_product_id":"np_d_test","capability_status":"ENABLED"}';
const signer = crypto.createSign('RSA-SHA256');
signer.update(mockPayload, 'utf8');
const respSig = signer.sign(privateKey, 'base64');
const rawResp = `{"alipay_aipay_nowpaydirect_charge_query_response":${mockPayload},"sign":"${respSig}"}`;
assert.equal(verifyAlipaySignature(rawResp, 'alipay_aipay_nowpaydirect_charge_query_response', respSig, publicKey), true);

// 2. Test full NowPay Direct router flow (Mock mode: products -> purchase -> consult -> pay -> consult ALLOW -> quota verify idempotency -> refresh)
const store = createInMemoryMockStore();
const handler = createNowPayHandler(
  {
    NOWPAY_MODE: 'mock',
    NOWPAY_LIFETIME_PRODUCT_ID: 'np_d_life',
    NOWPAY_DURATION_PRODUCT_ID: 'np_d_dur',
    NOWPAY_QUOTA_PRODUCT_ID: 'np_d_quota',
  },
  store
);

async function call(method, path, body = null) {
  const req = new Request(`http://127.0.0.1:8787${path}`, {
    method,
    headers: body ? { 'Content-Type': 'application/json' } : {},
    body: body ? JSON.stringify(body) : undefined,
  });
  const res = await handler(req);
  return { status: res.status, data: await res.json() };
}

const buyer = 'nm_mac_testbuyer001';

const prod = await call('GET', '/api/nowpay/products');
assert.equal(prod.status, 200);
assert.equal(prod.data.products.length, 3);
assert.equal(prod.data.products[0].isEnabled, true);

const beforeConsult = await call('POST', '/api/nowpay/consult', { externalBuyerId: buyer });
assert.equal(beforeConsult.data.decision, 'PURCHASE_REQUIRED');
assert.equal(beforeConsult.data.hasActivePro, false);

const buy = await call('POST', '/api/nowpay/purchase', {
  outRequestNo: 'buy_test_001',
  outProductId: 'np_d_life',
  externalBuyerId: buyer,
});
assert.equal(buy.status, 200);
assert.ok(buy.data.purchase_url.includes('/mock/checkout'));

const paid = await call('POST', '/mock/complete', { outRequestNo: 'buy_test_001' });
assert.equal(paid.data.ok, true);

const afterConsult = await call('POST', '/api/nowpay/consult', { externalBuyerId: buyer });
assert.equal(afterConsult.data.decision, 'ALLOW');
assert.equal(afterConsult.data.hasActivePro, true);
assert.equal(afterConsult.data.activePlan, 'lifetime');

// 3. Test Quota purchase + idempotent verify + refresh
const buyQuota = await call('POST', '/api/nowpay/purchase', {
  outRequestNo: 'buy_quota_001',
  outProductId: 'np_d_quota',
  externalBuyerId: buyer,
});
assert.equal(buyQuota.status, 200);
await call('POST', '/mock/complete', { outRequestNo: 'buy_quota_001' });

const qBal = await call('POST', '/api/nowpay/quota/query', { outProductId: 'np_d_quota', externalBuyerId: buyer });
assert.equal(qBal.data.remaining, 100);

const v1 = await call('POST', '/api/nowpay/quota/verify', { outRequestNo: 'use_001', outProductId: 'np_d_quota', externalBuyerId: buyer, quantity: 3 });
assert.equal(v1.data.status, 'SUCCESS');
assert.equal(v1.data.remaining, 97);

// Duplicate verify with same outRequestNo must be idempotent (still 97!)
const vDup = await call('POST', '/api/nowpay/quota/verify', { outRequestNo: 'use_001', outProductId: 'np_d_quota', externalBuyerId: buyer, quantity: 3 });
assert.equal(vDup.data.remaining, 97);

const refreshed = await call('POST', '/api/nowpay/quota/refresh', { outRequestNo: 'use_001', outProductId: 'np_d_quota', externalBuyerId: buyer });
assert.equal(refreshed.data.status, 'SUCCESS');
assert.equal(refreshed.data.remaining, 97);

// 4. Test 3-device seat limit & unbind flow
const d1 = await call('POST', '/api/nowpay/consult', { externalBuyerId: buyer, deviceId: 'mac-1', deviceName: 'MacBook Pro' });
assert.equal(d1.data.decision, 'ALLOW');
assert.equal(d1.data.boundDevices.length, 1);

const d2 = await call('POST', '/api/nowpay/consult', { externalBuyerId: buyer, deviceId: 'mac-2', deviceName: 'Mac Studio' });
assert.equal(d2.data.decision, 'ALLOW');
assert.equal(d2.data.boundDevices.length, 2);

const d3 = await call('POST', '/api/nowpay/consult', { externalBuyerId: buyer, deviceId: 'mac-3', deviceName: 'Mac mini' });
assert.equal(d3.data.decision, 'ALLOW');
assert.equal(d3.data.boundDevices.length, 3);

// 4th Mac must be denied with deviceLimitExceeded
const d4 = await call('POST', '/api/nowpay/consult', { externalBuyerId: buyer, deviceId: 'mac-4', deviceName: 'iMac' });
assert.equal(d4.data.decision, 'DENY');
assert.equal(d4.data.hasActivePro, false);
assert.equal(d4.data.deviceLimitExceeded, true);
assert.equal(d4.data.maxDevices, 3);

// Unbind mac-1, then mac-4 succeeds
const unbind = await call('POST', '/api/nowpay/devices/unbind', { externalBuyerId: buyer, deviceId: 'mac-1' });
assert.equal(unbind.data.ok, true);
assert.equal(unbind.data.boundDevices.length, 2);

const d4Retry = await call('POST', '/api/nowpay/consult', { externalBuyerId: buyer, deviceId: 'mac-4', deviceName: 'iMac' });
assert.equal(d4Retry.data.decision, 'ALLOW');
assert.equal(d4Retry.data.hasActivePro, true);
assert.equal(d4Retry.data.boundDevices.length, 3);

// 5. Test Cloudflare KV device store persistence (`env.NOWPAY_DEVICES`)
const kvMap = new Map();
const fakeKV = {
  async get(k) { return kvMap.has(k) ? kvMap.get(k) : null; },
  async put(k, v) { kvMap.set(k, v); },
  async delete(k) { kvMap.delete(k); },
};
const kvHandler = createNowPayHandler(
  {
    NOWPAY_MODE: 'mock',
    NOWPAY_MAX_DEVICES: '3',
    NOWPAY_ADMIN_TOKEN: 'secret-admin-token',
    NOWPAY_LIFETIME_PRODUCT_ID: 'np_d_life',
    NOWPAY_DEVICES: fakeKV,
  },
  store
);
const kvHealth = await (await kvHandler(new Request('http://127.0.0.1:8787/health'))).json();
assert.equal(kvHealth.kvPersistence, true);

const kvConsult1 = await (
  await kvHandler(
    new Request('http://127.0.0.1:8787/api/nowpay/consult', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ externalBuyerId: buyer, deviceId: 'kv-mac-1', deviceName: 'M4 Max' }),
    })
  )
).json();
assert.equal(kvConsult1.decision, 'ALLOW');
assert.equal(kvConsult1.boundDevices.length, 1);
assert.ok(kvMap.has(`devices:${buyer}`), 'KV should persist device seats under devices:<buyer>');

// 6. Test Admin License CRUD & Client Redemption + Revocation
const adminHeaders = { 'Content-Type': 'application/json', Authorization: 'Bearer secret-admin-token' };
const createdLic = await (
  await kvHandler(new Request('http://127.0.0.1:8787/api/admin/licenses', {
    method: 'POST',
    headers: adminHeaders,
    body: JSON.stringify({ plan: 'year', count: 2, note: 'promo' }),
  }))
).json();
assert.equal(createdLic.ok, true);
assert.equal(createdLic.created.length, 2);
const testCode = createdLic.created[0].code;
assert.ok(testCode.startsWith('NM-YEAR-'));

const listLic = await (
  await kvHandler(new Request('http://127.0.0.1:8787/api/admin/licenses', { headers: adminHeaders }))
).json();
assert.equal(listLic.licenses.length, 2);

const actLic = await (
  await kvHandler(new Request('http://127.0.0.1:8787/api/nowpay/license/activate', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ code: testCode, deviceId: 'mac-lic-1', deviceName: 'MacBook Air' }),
  }))
).json();
assert.equal(actLic.ok, true);
assert.equal(actLic.plan, 'year');
assert.ok(actLic.expiresAt);

const revokedLic = await (
  await kvHandler(new Request(`http://127.0.0.1:8787/api/admin/licenses/${testCode}`, {
    method: 'PATCH',
    headers: adminHeaders,
    body: JSON.stringify({ status: 'revoked', note: '已收回' }),
  }))
).json();
assert.equal(revokedLic.license.status, 'revoked');

const actAfterRevoke = await (
  await kvHandler(new Request('http://127.0.0.1:8787/api/nowpay/license/activate', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ code: testCode, deviceId: 'mac-lic-1', deviceName: 'MacBook Air' }),
  }))
).json();
assert.equal(actAfterRevoke.ok, false);

const delLic = await (
  await kvHandler(new Request(`http://127.0.0.1:8787/api/admin/licenses/${testCode}`, {
    method: 'DELETE',
    headers: adminHeaders,
  }))
).json();
assert.equal(delLic.ok, true);

console.log('ALL NOWPAY DIRECT SERVER TESTS PASSED');
