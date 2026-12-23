import crypto from 'node:crypto';

const ALIPAY_GATEWAY = 'https://openapi.alipay.com/gateway.do';

/**
 * Normalizes raw base64 or PEM-formatted RSA keys from Alipay Open Platform Key Tool.
 */
export function normalizePem(key, type) {
  if (!key) return '';
  const trimmed = key.trim().replace(/\\n/g, '\n');
  if (trimmed.includes('-----BEGIN')) {
    return trimmed;
  }
  const clean = trimmed.replace(/\s+/g, '');
  const lines = clean.match(/.{1,64}/g) || [];
  const header = type === 'private' ? 'PRIVATE KEY' : 'PUBLIC KEY';
  return `-----BEGIN ${header}-----\n${lines.join('\n')}\n-----END ${header}-----`;
}

function formatAlipayTimestamp(date = new Date()) {
  // Alipay requires GMT+8 yyyy-MM-dd HH:mm:ss
  const gmt8 = new Date(date.getTime() + 8 * 3600 * 1000);
  const pad = (n) => String(n).padStart(2, '0');
  return (
    `${gmt8.getUTCFullYear()}-${pad(gmt8.getUTCMonth() + 1)}-${pad(gmt8.getUTCDate())} ` +
    `${pad(gmt8.getUTCHours())}:${pad(gmt8.getUTCMinutes())}:${pad(gmt8.getUTCSeconds())}`
  );
}

/**
 * Signs Alipay OpenAPI parameters using RSA2 (SHA256withRSA).
 */
export function signAlipayParams(params, privateKeyRaw) {
  const sortedKeys = Object.keys(params)
    .filter((k) => k !== 'sign' && params[k] !== undefined && params[k] !== null && params[k] !== '')
    .sort();
  const signContent = sortedKeys.map((k) => `${k}=${params[k]}`).join('&');
  const pem = normalizePem(privateKeyRaw, 'private');
  const signer = crypto.createSign('RSA-SHA256');
  signer.update(signContent, 'utf8');
  signer.end();
  return signer.sign(pem, 'base64');
}

/**
 * Verifies Alipay OpenAPI response signature using Alipay Public Key (RSA2).
 */
export function verifyAlipaySignature(rawResponseJsonString, responseKey, sign, alipayPublicKeyRaw) {
  if (!alipayPublicKeyRaw || !sign) return true;
  // Extract exact raw JSON substring for `<responseKey>` to preserve key order/formatting
  const marker = `"${responseKey}":`;
  const idx = rawResponseJsonString.indexOf(marker);
  if (idx === -1) return false;
  let start = idx + marker.length;
  while (start < rawResponseJsonString.length && /\s/.test(rawResponseJsonString[start])) start++;
  if (rawResponseJsonString[start] !== '{') return false;

  let depth = 0;
  let inString = false;
  let escape = false;
  let end = -1;
  for (let i = start; i < rawResponseJsonString.length; i++) {
    const ch = rawResponseJsonString[i];
    if (escape) {
      escape = false;
      continue;
    }
    if (ch === '\\' && inString) {
      escape = true;
      continue;
    }
    if (ch === '"') {
      inString = !inString;
      continue;
    }
    if (!inString) {
      if (ch === '{') depth++;
      else if (ch === '}') {
        depth--;
        if (depth === 0) {
          end = i;
          break;
        }
      }
    }
  }
  if (end === -1) return false;
  const payload = rawResponseJsonString.slice(start, end + 1);
  const pem = normalizePem(alipayPublicKeyRaw, 'public');
  const verifier = crypto.createVerify('RSA-SHA256');
  verifier.update(payload, 'utf8');
  verifier.end();
  return verifier.verify(pem, sign, 'base64');
}

/**
 * Low-level Alipay OpenAPI gateway caller for NowPay Direct (`alipay.aipay.nowpaydirect.*`).
 */
export async function callAlipayNowPayDirect({ method, bizContent, config }) {
  const commonParams = {
    app_id: config.appId,
    method,
    format: 'JSON',
    charset: 'utf-8',
    sign_type: 'RSA2',
    timestamp: formatAlipayTimestamp(),
    version: '1.0',
    biz_content: JSON.stringify(bizContent),
  };

  commonParams.sign = signAlipayParams(commonParams, config.privateKey);

  const formBody = new URLSearchParams(commonParams).toString();
  const res = await fetch(config.gateway || ALIPAY_GATEWAY, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded;charset=utf-8' },
    body: formBody,
  });

  const rawText = await res.text();
  if (!res.ok) {
    throw new Error(`Alipay HTTP ${res.status}: ${rawText.slice(0, 300)}`);
  }

  let parsed;
  try {
    parsed = JSON.parse(rawText);
  } catch {
    throw new Error(`Alipay invalid JSON response: ${rawText.slice(0, 300)}`);
  }

  const responseKey = `${method.replace(/\./g, '_')}_response`;
  const body = parsed[responseKey];
  if (!body) {
    throw new Error(`Missing ${responseKey} in Alipay response: ${rawText.slice(0, 300)}`);
  }

  if (config.alipayPublicKey && parsed.sign) {
    const valid = verifyAlipaySignature(rawText, responseKey, parsed.sign, config.alipayPublicKey);
    if (!valid) {
      throw new Error(`Alipay RSA2 response signature verification failed for ${method}`);
    }
  }

  if (body.code && body.code !== '10000') {
    const detail = body.sub_msg || body.msg || body.code;
    throw new Error(`Alipay error [${body.code}/${body.sub_code || ''}]: ${detail}`);
  }

  return body;
}

/**
 * High-level Alipay NowPay Direct client supporting both Live Alipay OpenAPI and local Mock mode.
 */
export class NowPayDirectService {
  constructor(config, mockStore = null, deviceStore = null) {
    this.config = config;
    this.mockStore = mockStore || createInMemoryMockStore();
    this.deviceStore = deviceStore || this.mockStore;
  }

  get isLive() {
    return this.config.mode === 'live';
  }

  assertLiveCredentials() {
    if (!this.config.appId || !this.config.privateKey) {
      throw new Error(
        '支付宝直连 Live 模式缺少凭据：请在 server/nowpay/.env 或 Cloudflare Workers Secrets 中配置 ALIPAY_APP_ID、ALIPAY_PRIVATE_KEY 与 ALIPAY_PUBLIC_KEY'
      );
    }
  }

  configuredProducts() {
    const products = [];
    if (this.config.lifetimeProductId) {
      products.push({
        outProductId: this.config.lifetimeProductId,
        plan: 'lifetime',
        chargeType: 'ONE_TIME',
        title: 'NeatMac Pro 终身买断版',
        subtitle: '168 元/套 · 一次付费永久有效，最多支持 3 台 Mac 设备',
        defaultSkus: [
          { skuId: 'sku_lifetime_default', title: '终身买断（最多 3 台设备）', priceYuan: '168.00', durationDays: null, quotaQuantity: null, quotaUnit: null },
        ],
      });
    }
    if (this.config.durationProductId) {
      products.push({
        outProductId: this.config.durationProductId,
        plan: 'duration',
        chargeType: 'ONE_TIME_DURATION',
        title: 'NeatMac Pro 周期会员',
        subtitle: '月付 18 元 / 年付 78 元 · 有效期内解锁全部 Pro 权益，最多支持 3 台 Mac 设备',
        defaultSkus: [
          { skuId: 'sku_month_30d', title: '月付（30 天 · 3 台设备）', priceYuan: '18.00', durationDays: 30, quotaQuantity: null, quotaUnit: null },
          { skuId: 'sku_year_365d', title: '年付（365 天 · 3 台设备）', priceYuan: '78.00', durationDays: 365, quotaQuantity: null, quotaUnit: null },
        ],
      });
    }
    if (this.config.quotaProductId) {
      products.push({
        outProductId: this.config.quotaProductId,
        plan: 'quota',
        chargeType: 'QUANTITY',
        title: 'NeatMac AI 识图次数包',
        subtitle: '按次灵活扣减，适合高频 AI 选片场景（预留能力）',
        defaultSkus: [
          { skuId: 'sku_quota_100', title: '100 次额度包', priceYuan: '9.90', durationDays: null, quotaQuantity: 100, quotaUnit: 'COUNT' },
        ],
      });
    }
    return products;
  }

  // 1. alipay.aipay.nowpaydirect.charge.query
  async queryCharge(outProductId) {
    if (!this.isLive) {
      const meta = this.configuredProducts().find((p) => p.outProductId === outProductId);
      if (!meta) {
        return { out_product_id: outProductId, capability_status: 'DISABLED', skus: [] };
      }
      return {
        out_product_id: meta.outProductId,
        capability_status: 'ENABLED',
        billing_mode: meta.chargeType,
        charge_type: meta.chargeType,
        title: meta.title,
        subtitle: meta.subtitle,
        skus: meta.defaultSkus,
      };
    }

    this.assertLiveCredentials();
    return callAlipayNowPayDirect({
      method: 'alipay.aipay.nowpaydirect.charge.query',
      bizContent: { out_product_id: outProductId },
      config: this.config,
    });
  }

  // 2. alipay.aipay.nowpaydirect.purchase.create
  async createPurchase({ outRequestNo, outProductId, externalBuyerId, skuId, callbackUrl, baseOrigin }) {
    if (!outRequestNo || !outProductId || !externalBuyerId) {
      throw new Error('Missing required fields: outRequestNo, outProductId, externalBuyerId');
    }

    if (!this.isLive) {
      const existing = this.mockStore.getOrder(outRequestNo);
      if (existing) {
        return {
          out_request_no: existing.outRequestNo,
          out_product_id: existing.outProductId,
          purchase_url: existing.purchaseUrl,
          mode: 'mock',
        };
      }
      const meta = this.configuredProducts().find((p) => p.outProductId === outProductId);
      const sku = meta?.defaultSkus?.find((s) => s.skuId === skuId) || meta?.defaultSkus?.[0] || null;
      const origin = baseOrigin || `http://127.0.0.1:${this.config.port || 8787}`;
      const purchaseUrl = `${origin}/mock/checkout?out_request_no=${encodeURIComponent(outRequestNo)}`;
      this.mockStore.saveOrder({
        outRequestNo,
        outProductId,
        externalBuyerId,
        skuId: sku?.skuId || skuId || null,
        plan: meta?.plan || 'lifetime',
        title: meta?.title || outProductId,
        skuTitle: sku?.title || '标准版',
        priceYuan: sku?.priceYuan || '0.01',
        durationDays: sku?.durationDays || null,
        quotaQuantity: sku?.quotaQuantity || null,
        quotaUnit: sku?.quotaUnit || 'COUNT',
        status: 'PENDING',
        purchaseUrl,
        createdAt: new Date().toISOString(),
      });
      return {
        out_request_no: outRequestNo,
        out_product_id: outProductId,
        purchase_url: purchaseUrl,
        mode: 'mock',
      };
    }

    this.assertLiveCredentials();
    const bizContent = {
      out_request_no: outRequestNo,
      out_product_id: outProductId,
      external_buyer_id: externalBuyerId,
    };
    if (skuId) bizContent.sku_id = skuId;
    if (callbackUrl) bizContent.callback_url = callbackUrl;

    const res = await callAlipayNowPayDirect({
      method: 'alipay.aipay.nowpaydirect.purchase.create',
      bizContent,
      config: this.config,
    });
    return {
      out_request_no: outRequestNo,
      out_product_id: outProductId,
      purchase_url: res.purchase_url || res.pay_url || res.url || '',
      purchase_qr_code: res.purchase_qr_code || null,
      expire_time: res.expire_time || null,
      raw: res,
      mode: 'live',
    };
  }

  // 3. alipay.aipay.nowpaydirect.purchase.consult
  async consultPurchase({ outProductId, externalBuyerId }) {
    if (!outProductId || !externalBuyerId) {
      throw new Error('Missing required fields: outProductId, externalBuyerId');
    }

    if (!this.isLive) {
      const ent = this.mockStore.getEntitlement(externalBuyerId, outProductId);
      const now = Date.now();
      if (ent) {
        if (!ent.validUntil || new Date(ent.validUntil).getTime() > now) {
          return {
            decision: 'ALLOW',
            out_product_id: outProductId,
            valid_from: ent.validFrom,
            valid_until: ent.validUntil || null,
            mode: 'mock',
          };
        }
      }
      return {
        decision: 'PURCHASE_REQUIRED',
        out_product_id: outProductId,
        valid_from: null,
        valid_until: null,
        mode: 'mock',
      };
    }

    this.assertLiveCredentials();
    const res = await callAlipayNowPayDirect({
      method: 'alipay.aipay.nowpaydirect.purchase.consult',
      bizContent: {
        out_product_id: outProductId,
        external_buyer_id: externalBuyerId,
      },
      config: this.config,
    });
    return {
      decision: res.decision || 'PURCHASE_REQUIRED',
      out_product_id: outProductId,
      valid_from: res.valid_from || null,
      valid_until: res.valid_until || null,
      purchase_url: res.purchase_url || null,
      raw: res,
      mode: 'live',
    };
  }

  // Unified Pro consult across Lifetime + Duration products, enforcing max 3 bound devices per buyer
  async consultProEntitlement({ externalBuyerId, deviceId = null, deviceName = null }) {
    const maxDevices = Number(this.config.maxDevices || 3);
    const candidates = [
      this.config.lifetimeProductId ? { id: this.config.lifetimeProductId, plan: 'lifetime' } : null,
      this.config.durationProductId ? { id: this.config.durationProductId, plan: 'duration' } : null,
    ].filter(Boolean);

    let fallbackPurchaseUrl = null;
    for (const c of candidates) {
      const res = await this.consultPurchase({ outProductId: c.id, externalBuyerId });
      if (res.decision === 'ALLOW') {
        const seat = deviceId
          ? await this.deviceStore.bindOrCheckDevice({ externalBuyerId, deviceId, deviceName, maxDevices })
          : { allowed: true, maxDevices, boundDevices: await this.deviceStore.getDevices(externalBuyerId) };

        if (!seat.allowed) {
          return {
            decision: 'DENY',
            hasActivePro: false,
            activePlan: c.plan,
            activeProductId: c.id,
            validFrom: res.valid_from || null,
            validUntil: res.valid_until || null,
            purchaseUrl: null,
            maxDevices: seat.maxDevices,
            boundDevices: seat.boundDevices,
            deviceLimitExceeded: true,
            error: `已达到最大设备上限（最多支持 ${seat.maxDevices} 台 Mac），请先解绑旧设备后再试`,
            mode: this.isLive ? 'live' : 'mock',
            checkedAt: new Date().toISOString(),
          };
        }

        return {
          decision: 'ALLOW',
          hasActivePro: true,
          activePlan: c.plan,
          activeProductId: c.id,
          validFrom: res.valid_from || null,
          validUntil: res.valid_until || null,
          purchaseUrl: null,
          maxDevices: seat.maxDevices,
          boundDevices: seat.boundDevices,
          deviceLimitExceeded: false,
          mode: this.isLive ? 'live' : 'mock',
          checkedAt: new Date().toISOString(),
        };
      }
      if (!fallbackPurchaseUrl && res.purchase_url) {
        fallbackPurchaseUrl = res.purchase_url;
      }
    }

    return {
      decision: 'PURCHASE_REQUIRED',
      hasActivePro: false,
      activePlan: null,
      activeProductId: null,
      validFrom: null,
      validUntil: null,
      purchaseUrl: fallbackPurchaseUrl,
      maxDevices,
      boundDevices: await this.deviceStore.getDevices(externalBuyerId),
      deviceLimitExceeded: false,
      mode: this.isLive ? 'live' : 'mock',
      checkedAt: new Date().toISOString(),
    };
  }

  async unbindDevice({ externalBuyerId, deviceId }) {
    const maxDevices = Number(this.config.maxDevices || 3);
    const boundDevices = await this.deviceStore.unbindDevice({ externalBuyerId, deviceId });
    return { ok: true, maxDevices, boundDevices };
  }

  // 4. alipay.aipay.nowpaydirect.quota.query
  async queryQuota({ outProductId, externalBuyerId }) {
    if (!this.isLive) {
      const q = this.mockStore.getQuota(externalBuyerId, outProductId);
      return {
        out_product_id: outProductId,
        quota_unit: q.quotaUnit,
        total: q.total,
        used: q.used,
        remaining: Math.max(0, q.total - q.used),
        mode: 'mock',
      };
    }

    const res = await callAlipayNowPayDirect({
      method: 'alipay.aipay.nowpaydirect.quota.query',
      bizContent: {
        out_product_id: outProductId,
        external_buyer_id: externalBuyerId,
      },
      config: this.config,
    });
    return {
      out_product_id: outProductId,
      quota_unit: res.quota_unit || 'COUNT',
      total: Number(res.total ?? 0),
      used: Number(res.used ?? 0),
      remaining: Number(res.remaining ?? 0),
      raw: res,
      mode: 'live',
    };
  }

  // 5. alipay.aipay.nowpaydirect.quota.verify
  async verifyQuota({ outRequestNo, outProductId, externalBuyerId, quantity = 1, scene = 'default' }) {
    if (!outRequestNo || !outProductId || !externalBuyerId) {
      throw new Error('Missing required fields: outRequestNo, outProductId, externalBuyerId');
    }
    if (!this.isLive) {
      return this.mockStore.verifyQuota({ outRequestNo, outProductId, externalBuyerId, quantity, scene });
    }

    const res = await callAlipayNowPayDirect({
      method: 'alipay.aipay.nowpaydirect.quota.verify',
      bizContent: {
        out_request_no: outRequestNo,
        out_product_id: outProductId,
        external_buyer_id: externalBuyerId,
        consume_quantity: quantity,
      },
      config: this.config,
    });
    return {
      out_request_no: outRequestNo,
      status: res.verify_status || 'SUCCESS',
      consumed_quantity: quantity,
      remaining: res.remaining !== undefined ? Number(res.remaining) : null,
      raw: res,
      mode: 'live',
    };
  }

  // 6. alipay.aipay.nowpaydirect.quota.refresh
  async refreshQuota({ outRequestNo, outProductId, externalBuyerId }) {
    if (!outRequestNo || !outProductId || !externalBuyerId) {
      throw new Error('Missing required fields: outRequestNo, outProductId, externalBuyerId');
    }
    if (!this.isLive) {
      return this.mockStore.refreshQuota(outRequestNo);
    }

    const res = await callAlipayNowPayDirect({
      method: 'alipay.aipay.nowpaydirect.quota.refresh',
      bizContent: {
        out_request_no: outRequestNo,
        out_product_id: outProductId,
        external_buyer_id: externalBuyerId,
      },
      config: this.config,
    });
    return {
      out_request_no: outRequestNo,
      status: res.verify_status || 'SUCCESS',
      remaining: res.remaining !== undefined ? Number(res.remaining) : null,
      raw: res,
      mode: 'live',
    };
  }
}

/**
 * Persistent device seat store backed by Cloudflare Workers KV (`env.NOWPAY_DEVICES`).
 */
export function createCloudflareKVDeviceStore(kvNamespace) {
  const keyFor = (buyerId) => `devices:${buyerId}`;

  async function getDevices(externalBuyerId) {
    const raw = await kvNamespace.get(keyFor(externalBuyerId));
    if (!raw) return [];
    try {
      const parsed = JSON.parse(raw);
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  }

  async function saveDevices(externalBuyerId, list) {
    await kvNamespace.put(keyFor(externalBuyerId), JSON.stringify(list));
  }

  return {
    getDevices,
    async bindOrCheckDevice({ externalBuyerId, deviceId, deviceName, maxDevices = 3 }) {
      const list = await getDevices(externalBuyerId);
      const now = new Date().toISOString();
      const idx = list.findIndex((d) => d.deviceId === deviceId);
      if (idx !== -1) {
        list[idx] = {
          ...list[idx],
          deviceName: deviceName || list[idx].deviceName || 'Mac',
          lastSeenAt: now,
        };
        await saveDevices(externalBuyerId, list);
        return { allowed: true, maxDevices, boundDevices: list };
      }
      if (list.length >= maxDevices) {
        return { allowed: false, maxDevices, boundDevices: list };
      }
      list.push({
        deviceId,
        deviceName: deviceName || 'Mac',
        boundAt: now,
        lastSeenAt: now,
      });
      await saveDevices(externalBuyerId, list);
      return { allowed: true, maxDevices, boundDevices: list };
    },
    async unbindDevice({ externalBuyerId, deviceId }) {
      const list = await getDevices(externalBuyerId);
      const filtered = list.filter((d) => d.deviceId !== deviceId);
      await saveDevices(externalBuyerId, filtered);
      return filtered;
    },
  };
}

export function createInMemoryMockStore(initialState = null, onPersist = null) {
  const state = initialState || {
    orders: {},
    entitlements: {},
    quotas: {},
    quotaLogs: {},
    devices: {},
  };
  if (!state.devices) state.devices = {};

  const persist = () => {
    if (onPersist) onPersist(state);
  };

  const entKey = (buyerId, productId) => `${buyerId}::${productId}`;

  return {
    getDevices(externalBuyerId) {
      return Array.isArray(state.devices[externalBuyerId]) ? state.devices[externalBuyerId] : [];
    },
    bindOrCheckDevice({ externalBuyerId, deviceId, deviceName, maxDevices = 3 }) {
      const list = Array.isArray(state.devices[externalBuyerId]) ? [...state.devices[externalBuyerId]] : [];
      const now = new Date().toISOString();
      const idx = list.findIndex((d) => d.deviceId === deviceId);
      if (idx !== -1) {
        list[idx] = {
          ...list[idx],
          deviceName: deviceName || list[idx].deviceName || 'Mac',
          lastSeenAt: now,
        };
        state.devices[externalBuyerId] = list;
        persist();
        return { allowed: true, maxDevices, boundDevices: list };
      }
      if (list.length >= maxDevices) {
        return { allowed: false, maxDevices, boundDevices: list };
      }
      list.push({
        deviceId,
        deviceName: deviceName || 'Mac',
        boundAt: now,
        lastSeenAt: now,
      });
      state.devices[externalBuyerId] = list;
      persist();
      return { allowed: true, maxDevices, boundDevices: list };
    },
    unbindDevice({ externalBuyerId, deviceId }) {
      const list = Array.isArray(state.devices[externalBuyerId]) ? state.devices[externalBuyerId] : [];
      const filtered = list.filter((d) => d.deviceId !== deviceId);
      state.devices[externalBuyerId] = filtered;
      persist();
      return filtered;
    },
    getOrder(outRequestNo) {
      return state.orders[outRequestNo] || null;
    },
    saveOrder(order) {
      state.orders[order.outRequestNo] = order;
      persist();
      return order;
    },
    completeMockOrder(outRequestNo) {
      const order = state.orders[outRequestNo];
      if (!order) return null;
      if (order.status === 'PAID') return order;

      order.status = 'PAID';
      order.paidAt = new Date().toISOString();

      if (order.plan === 'quota') {
        const key = entKey(order.externalBuyerId, order.outProductId);
        const existing = state.quotas[key] || { total: 0, used: 0, quotaUnit: order.quotaUnit || 'COUNT' };
        existing.total += Number(order.quotaQuantity || 100);
        state.quotas[key] = existing;
      } else {
        const key = entKey(order.externalBuyerId, order.outProductId);
        const now = new Date();
        const validUntil = order.durationDays
          ? new Date(now.getTime() + order.durationDays * 86400 * 1000).toISOString()
          : null;
        state.entitlements[key] = {
          externalBuyerId: order.externalBuyerId,
          outProductId: order.outProductId,
          plan: order.plan,
          validFrom: now.toISOString(),
          validUntil,
        };
      }
      persist();
      return order;
    },
    revokeMockEntitlement(externalBuyerId) {
      for (const key of Object.keys(state.entitlements)) {
        if (key.startsWith(`${externalBuyerId}::`)) {
          delete state.entitlements[key];
        }
      }
      persist();
    },
    getEntitlement(externalBuyerId, outProductId) {
      return state.entitlements[entKey(externalBuyerId, outProductId)] || null;
    },
    getQuota(externalBuyerId, outProductId) {
      return state.quotas[entKey(externalBuyerId, outProductId)] || { total: 0, used: 0, quotaUnit: 'COUNT' };
    },
    verifyQuota({ outRequestNo, outProductId, externalBuyerId, quantity }) {
      // Strictly idempotent by outRequestNo
      if (state.quotaLogs[outRequestNo]) {
        return state.quotaLogs[outRequestNo];
      }
      const key = entKey(externalBuyerId, outProductId);
      const q = state.quotas[key] || { total: 0, used: 0, quotaUnit: 'COUNT' };
      const remaining = Math.max(0, q.total - q.used);
      if (remaining < quantity) {
        const fail = {
          out_request_no: outRequestNo,
          status: 'FAILED',
          error: 'INSUFFICIENT_QUOTA',
          consumed_quantity: 0,
          remaining,
          mode: 'mock',
        };
        state.quotaLogs[outRequestNo] = fail;
        persist();
        return fail;
      }
      q.used += quantity;
      state.quotas[key] = q;
      const ok = {
        out_request_no: outRequestNo,
        status: 'SUCCESS',
        consumed_quantity: quantity,
        remaining: Math.max(0, q.total - q.used),
        mode: 'mock',
      };
      state.quotaLogs[outRequestNo] = ok;
      persist();
      return ok;
    },
    refreshQuota(outRequestNo) {
      return (
        state.quotaLogs[outRequestNo] || {
          out_request_no: outRequestNo,
          status: 'NOT_FOUND',
          consumed_quantity: 0,
          remaining: null,
          mode: 'mock',
        }
      );
    },
  };
}
