import { createCloudflareKVDeviceStore, NowPayDirectService } from './alipay-nowpay.mjs';
import { createLicenseStore } from './license.mjs';

function json(data, status = 200) {
  return new Response(JSON.stringify(data, null, 2), {
    status,
    headers: {
      'Content-Type': 'application/json; charset=utf-8',
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type, Authorization',
    },
  });
}

function html(markup, status = 200) {
  return new Response(markup, {
    status,
    headers: { 'Content-Type': 'text/html; charset=utf-8' },
  });
}

export function buildConfigFromEnv(env = {}) {
  const mode = (env.NOWPAY_MODE || 'live').toLowerCase();
  return {
    mode,
    port: Number(env.PORT || 8787),
    maxDevices: Number(env.NOWPAY_MAX_DEVICES || 3),
    appId: env.ALIPAY_APP_ID || '',
    privateKey: env.ALIPAY_PRIVATE_KEY || '',
    alipayPublicKey: env.ALIPAY_PUBLIC_KEY || '',
    gateway: env.ALIPAY_GATEWAY || 'https://openapi.alipay.com/gateway.do',
    lifetimeProductId: env.NOWPAY_LIFETIME_PRODUCT_ID || 'DIRECT_f539e176c3c939e7bf89a8d592f52e78',
    durationProductId: env.NOWPAY_DURATION_PRODUCT_ID || 'DIRECT_0daad976734d3920845577adfcbf7276',
    quotaProductId: env.NOWPAY_QUOTA_PRODUCT_ID || '',
    callbackUrl: env.NOWPAY_CALLBACK_URL || '',
  };
}

function formatDurationFromOption(opt) {
  const unitRaw = String(opt.duration_unit || opt.period_unit || opt.cycle_unit || opt.time_unit || '').toUpperCase();
  const valRaw = opt.duration_value ?? opt.period_value ?? opt.cycle_value ?? opt.duration ?? opt.period ?? opt.duration_days ?? opt.durationDays ?? null;
  if (opt.duration_desc || opt.period_desc) {
    return {
      durationDays: valRaw !== null && !Number.isNaN(Number(valRaw)) ? Number(valRaw) : null,
      durationLabel: String(opt.duration_desc || opt.period_desc),
    };
  }
  if (valRaw !== null && !Number.isNaN(Number(valRaw))) {
    const num = Number(valRaw);
    if (unitRaw.includes('WEEK')) return { durationDays: num * 7, durationLabel: `${num}周` };
    if (unitRaw.includes('MONTH')) return { durationDays: num * 30, durationLabel: `${num}个月` };
    if (unitRaw.includes('YEAR')) return { durationDays: num * 365, durationLabel: `${num}年` };
    if (unitRaw.includes('DAY')) return { durationDays: num, durationLabel: `${num}天` };
    return { durationDays: num, durationLabel: num === 7 ? '1周' : num === 30 ? '1个月' : num === 365 ? '1年' : `${num}天` };
  }
  return { durationDays: null, durationLabel: null };
}

function normalizeChargingOptions(charge, fallbackSkus = []) {
  const rawList =
    (Array.isArray(charge?.charging_options) && charge.charging_options) ||
    (Array.isArray(charge?.skus) && charge.skus) ||
    (Array.isArray(charge?.sku_list) && charge.sku_list) ||
    null;

  if (!rawList || rawList.length === 0) {
    return fallbackSkus;
  }

  return rawList.map((opt, idx) => {
    const skuId = String(opt.sku_id || opt.option_id || opt.skuId || opt.id || `opt_${idx}`);
    const fallbackTitle = fallbackSkus[idx]?.title || `档位 ${idx + 1}`;
    const title = String(
      opt.sku_title ||
      opt.option_title ||
      opt.display_name ||
      opt.title ||
      opt.sku_name ||
      opt.spec_name ||
      opt.name ||
      opt.option_name ||
      opt.label ||
      fallbackTitle
    );
    const rawPrice = opt.priceYuan ?? opt.price_amount ?? opt.price ?? opt.amount ?? opt.sale_price ?? '0.00';
    const priceYuan = typeof rawPrice === 'number' ? rawPrice.toFixed(2) : String(rawPrice);
    const parsedDur = formatDurationFromOption(opt);
    const durationDays = parsedDur.durationDays ?? fallbackSkus[idx]?.durationDays ?? null;
    const durationLabel = parsedDur.durationLabel ?? null;
    const quotaQuantity = opt.quotaQuantity ?? opt.quota_quantity ?? fallbackSkus[idx]?.quotaQuantity ?? null;
    const quotaUnit = opt.quotaUnit ?? opt.quota_unit ?? fallbackSkus[idx]?.quotaUnit ?? null;
    return {
      skuId,
      title,
      priceYuan,
      durationDays: durationDays !== null ? Number(durationDays) : null,
      durationLabel,
      quotaQuantity: quotaQuantity !== null ? Number(quotaQuantity) : null,
      quotaUnit,
    };
  });
}

export function createNowPayHandler(env, mockStore = null) {
  const config = buildConfigFromEnv(env);
  const deviceStore = env?.NOWPAY_DEVICES ? createCloudflareKVDeviceStore(env.NOWPAY_DEVICES) : null;
  const licenseStore = createLicenseStore(env?.NOWPAY_DEVICES || null);
  const service = new NowPayDirectService(config, mockStore, deviceStore);
  const adminToken = env?.NOWPAY_ADMIN_TOKEN || '';

  function requireAdmin(request) {
    if (!adminToken) {
      return json({ error: 'NOWPAY_ADMIN_TOKEN is not configured on server' }, 503);
    }
    const auth = request.headers.get('Authorization') || '';
    const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
    if (token !== adminToken) {
      return json({ error: 'Unauthorized' }, 401);
    }
    return null;
  }

  return async function handleRequest(request) {
    if (request.method === 'OPTIONS') {
      return json({ ok: true }, 204);
    }

    const url = new URL(request.url);
    const path = url.pathname;
    const baseOrigin = `${url.protocol}//${url.host}`;

    try {
      if (request.method === 'GET' && path === '/health') {
        return json({
          ok: true,
          service: 'neatmac-nowpay-direct',
          mode: service.isLive ? 'live' : 'mock',
          kvPersistence: Boolean(env?.NOWPAY_DEVICES),
          maxDevices: config.maxDevices,
          productsConfigured: service.configuredProducts().map((p) => ({
            plan: p.plan,
            outProductId: p.outProductId,
          })),
        });
      }

      if (request.method === 'GET' && path === '/api/nowpay/products') {
        const defs = service.configuredProducts();
        const products = await Promise.all(
          defs.map(async (def) => {
            try {
              const charge = await service.queryCharge(def.outProductId);
              const status = charge.capability_status || 'ENABLED';
              return {
                outProductId: def.outProductId,
                plan: def.plan,
                chargeType: charge.billing_mode || charge.charge_type || def.chargeType,
                title: charge.product_name || charge.title || def.title,
                subtitle: def.subtitle,
                capabilityStatus: status,
                isEnabled: status === 'ENABLED',
                skus: normalizeChargingOptions(charge, def.defaultSkus),
              };
            } catch (err) {
              return {
                outProductId: def.outProductId,
                plan: def.plan,
                chargeType: def.chargeType,
                title: def.title,
                subtitle: def.subtitle,
                capabilityStatus: 'ERROR',
                isEnabled: false,
                error: err.message,
                skus: def.defaultSkus,
              };
            }
          })
        );
        return json({
          mode: service.isLive ? 'live' : 'mock',
          products,
        });
      }

      if (request.method === 'POST' && path === '/api/nowpay/purchase') {
        const body = await request.json();
        const result = await service.createPurchase({
          outRequestNo: body.outRequestNo || body.out_request_no,
          outProductId: body.outProductId || body.out_product_id,
          externalBuyerId: body.externalBuyerId || body.external_buyer_id,
          skuId: body.skuId || body.sku_id,
          callbackUrl: body.callbackUrl || config.callbackUrl || undefined,
          baseOrigin,
        });
        return json(result);
      }

      if (request.method === 'POST' && path === '/api/nowpay/consult') {
        const body = await request.json();
        const externalBuyerId = body.externalBuyerId || body.external_buyer_id;
        const deviceId = body.deviceId || body.device_id || null;
        const deviceName = body.deviceName || body.device_name || null;
        if (!externalBuyerId) {
          return json({ error: 'externalBuyerId is required' }, 400);
        }
        const outProductId = body.outProductId || body.out_product_id;
        if (outProductId) {
          const single = await service.consultPurchase({ outProductId, externalBuyerId });
          const maxDevices = Number(config.maxDevices || 3);
          let seat = { allowed: true, maxDevices, boundDevices: await service.deviceStore.getDevices(externalBuyerId) };
          if (single.decision === 'ALLOW' && deviceId) {
            seat = await service.deviceStore.bindOrCheckDevice({ externalBuyerId, deviceId, deviceName, maxDevices });
          }
          const allowed = single.decision === 'ALLOW' && seat.allowed;
          return json({
            decision: allowed ? 'ALLOW' : (single.decision === 'ALLOW' ? 'DENY' : single.decision),
            hasActivePro: allowed,
            activePlan: single.decision === 'ALLOW' ? (outProductId === config.lifetimeProductId ? 'lifetime' : 'duration') : null,
            activeProductId: single.decision === 'ALLOW' ? outProductId : null,
            validFrom: single.valid_from || null,
            validUntil: single.valid_until || null,
            purchaseUrl: single.purchase_url || null,
            maxDevices: seat.maxDevices,
            boundDevices: seat.boundDevices,
            deviceLimitExceeded: single.decision === 'ALLOW' && !seat.allowed,
            mode: single.mode,
            checkedAt: new Date().toISOString(),
          });
        }
        const result = await service.consultProEntitlement({ externalBuyerId, deviceId, deviceName });
        return json(result);
      }

      if (request.method === 'POST' && path === '/api/nowpay/devices/unbind') {
        const body = await request.json();
        const externalBuyerId = body.externalBuyerId || body.external_buyer_id;
        const deviceId = body.deviceId || body.device_id;
        if (!externalBuyerId || !deviceId) {
          return json({ error: 'externalBuyerId and deviceId are required' }, 400);
        }
        return json(await service.unbindDevice({ externalBuyerId, deviceId }));
      }

      // Public License Key redemption / verification / unbind
      if (request.method === 'POST' && (path === '/api/nowpay/license/activate' || path === '/api/nowpay/license/verify')) {
        const body = await request.json();
        const result = await licenseStore.activateForDevice({
          code: body.code,
          deviceId: body.deviceId || null,
          deviceName: body.deviceName || 'Mac',
        });
        return json(result, result.ok ? 200 : 400);
      }

      if (request.method === 'POST' && path === '/api/nowpay/license/unbind') {
        const body = await request.json();
        const result = await licenseStore.unbindDevice({ code: body.code, deviceId: body.deviceId });
        return json(result, result.ok ? 200 : 400);
      }

      // Admin License Key CRUD (protected by NOWPAY_ADMIN_TOKEN)
      if (path === '/api/admin/licenses' && request.method === 'GET') {
        const denied = requireAdmin(request);
        if (denied) return denied;
        return json({ ok: true, licenses: await licenseStore.listAll() });
      }

      if (path === '/api/admin/licenses' && request.method === 'POST') {
        const denied = requireAdmin(request);
        if (denied) return denied;
        const body = await request.json();
        const created = await licenseStore.createMany({
          plan: body.plan || 'lifetime',
          count: body.count || 1,
          maxDevices: body.maxDevices || 3,
          note: body.note || '',
          customCodes: body.customCodes || null,
        });
        return json({ ok: true, created });
      }

      if (path.startsWith('/api/admin/licenses/') && request.method === 'PATCH') {
        const denied = requireAdmin(request);
        if (denied) return denied;
        const code = decodeURIComponent(path.slice('/api/admin/licenses/'.length));
        const body = await request.json();
        const updated = await licenseStore.updateRecord(code, body);
        if (!updated) return json({ error: 'License not found' }, 404);
        return json({ ok: true, license: updated });
      }

      if (path.startsWith('/api/admin/licenses/') && request.method === 'DELETE') {
        const denied = requireAdmin(request);
        if (denied) return denied;
        const code = decodeURIComponent(path.slice('/api/admin/licenses/'.length));
        await licenseStore.deleteRecord(code);
        return json({ ok: true, deleted: code });
      }

      if (request.method === 'POST' && path === '/api/nowpay/quota/query') {
        const body = await request.json();
        const result = await service.queryQuota({
          outProductId: body.outProductId || body.out_product_id || config.quotaProductId,
          externalBuyerId: body.externalBuyerId || body.external_buyer_id,
        });
        return json(result);
      }

      if (request.method === 'POST' && path === '/api/nowpay/quota/verify') {
        const body = await request.json();
        const result = await service.verifyQuota({
          outRequestNo: body.outRequestNo || body.out_request_no,
          outProductId: body.outProductId || body.out_product_id || config.quotaProductId,
          externalBuyerId: body.externalBuyerId || body.external_buyer_id,
          quantity: Number(body.quantity ?? body.consume_quantity ?? 1),
          scene: body.scene || 'default',
        });
        return json(result);
      }

      if (request.method === 'POST' && path === '/api/nowpay/quota/refresh') {
        const body = await request.json();
        const result = await service.refreshQuota({
          outRequestNo: body.outRequestNo || body.out_request_no,
          outProductId: body.outProductId || body.out_product_id || config.quotaProductId,
          externalBuyerId: body.externalBuyerId || body.external_buyer_id,
        });
        return json(result);
      }

      // Mock checkout & reset endpoints (strictly disabled in live mode)
      if (!service.isLive && request.method === 'GET' && path === '/mock/checkout') {
        const outRequestNo = url.searchParams.get('out_request_no') || '';
        const order = service.mockStore.getOrder(outRequestNo);
        if (!order) {
          return html('<h2>Mock order not found</h2>', 404);
        }
        return html(renderMockCheckoutPage(order));
      }

      if (!service.isLive && request.method === 'POST' && path === '/mock/complete') {
        const body = await request.json();
        const order = service.mockStore.completeMockOrder(body.outRequestNo);
        if (!order) {
          return json({ error: 'Order not found' }, 404);
        }
        return json({ ok: true, order });
      }

      if (!service.isLive && request.method === 'POST' && path === '/mock/revoke') {
        const body = await request.json();
        service.mockStore.revokeMockEntitlement(body.externalBuyerId);
        return json({ ok: true });
      }

      return json({ error: 'Not Found' }, 404);
    } catch (err) {
      return json({ error: err.message || 'Internal Server Error' }, 500);
    }
  };
}

function renderMockCheckoutPage(order) {
  const isPaid = order.status === 'PAID';
  return `<!doctype html>
<html lang="zh-CN">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>支付宝即刻收 · 本地联调模拟收银台</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", sans-serif; background: #0f172a; color: #f8fafc; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; }
    .card { width: 420px; background: #1e293b; border: 1px solid rgba(255,255,255,0.12); border-radius: 18px; padding: 28px; box-shadow: 0 24px 60px rgba(0,0,0,0.45); }
    .badge { display: inline-block; padding: 4px 10px; border-radius: 999px; font-size: 12px; font-weight: 600; background: rgba(22,119,255,0.18); color: #60a5fa; margin-bottom: 12px; }
    h1 { font-size: 20px; margin: 0 0 6px; }
    .sub { color: #94a3b8; font-size: 13px; margin-bottom: 20px; }
    .row { display: flex; justify-content: space-between; padding: 9px 0; border-bottom: 1px solid rgba(255,255,255,0.07); font-size: 13px; }
    .row span:first-child { color: #94a3b8; }
    .price { font-size: 28px; font-weight: 700; color: #38bdf8; margin: 18px 0; text-align: center; }
    button { width: 100%; border: 0; border-radius: 11px; padding: 12px 16px; font-size: 15px; font-weight: 600; color: #fff; background: linear-gradient(135deg, #1677ff, #06b6d4); cursor: pointer; }
    button:disabled { opacity: 0.6; cursor: default; background: #10b981; }
    .hint { margin-top: 14px; font-size: 12px; color: #94a3b8; text-align: center; line-height: 1.5; }
  </style>
</head>
<body>
  <div class="card">
    <div class="badge">支付宝即刻收 · 本地 Mock 联调模式</div>
    <h1>${escapeHtml(order.title)}</h1>
    <div class="sub">${escapeHtml(order.skuTitle)} · 商品 ID: ${escapeHtml(order.outProductId)}</div>
    <div class="row"><span>请求单号</span><span>${escapeHtml(order.outRequestNo)}</span></div>
    <div class="row"><span>权益受益人</span><span>${escapeHtml(order.externalBuyerId)}</span></div>
    <div class="row"><span>当前状态</span><span id="statusText">${isPaid ? '已支付（权益已发放）' : '待支付'}</span></div>
    <div class="price">¥ ${escapeHtml(order.priceYuan)}</div>
    <button id="payBtn" ${isPaid ? 'disabled' : ''}>${isPaid ? '✓ 已模拟支付成功，可返回 NeatMac 刷新权益' : '模拟支付宝支付成功'}</button>
    <div class="hint">此页面仅在 <code>NOWPAY_MODE=mock</code> 本地联调时出现；配置真实 <code>ALIPAY_APP_ID</code> 与密钥并切换 <code>live</code> 后将直接跳转支付宝官方托管收银台。</div>
  </div>
  <script>
    const btn = document.getElementById('payBtn');
    btn?.addEventListener('click', async () => {
      btn.disabled = true;
      btn.textContent = '正在确认支付…';
      const res = await fetch('/mock/complete', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ outRequestNo: ${JSON.stringify(order.outRequestNo)} })
      });
      if (res.ok) {
        document.getElementById('statusText').textContent = '已支付（权益已发放）';
        btn.textContent = '✓ 已模拟支付成功，请返回 NeatMac 查看解锁状态';
      } else {
        btn.disabled = false;
        btn.textContent = '模拟支付失败，请重试';
      }
    });
  </script>
</body>
</html>`;
}

function escapeHtml(str) {
  return String(str ?? '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}
