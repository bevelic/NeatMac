# NeatMac 支付宝「即刻收」直连中转服务

轻量零依赖（纯 Node.js 18+ 内置 `node:crypto` / `node:http`，同时兼容 Cloudflare Workers），用于安全托管支付宝 `RSA2` 私钥并对接支付宝即刻收直连 6 大 OpenAPI：

- `GET  /api/nowpay/products` → `alipay.aipay.nowpaydirect.charge.query`
- `POST /api/nowpay/purchase` → `alipay.aipay.nowpaydirect.purchase.create`
- `POST /api/nowpay/consult`  → `alipay.aipay.nowpaydirect.purchase.consult`
- `POST /api/nowpay/quota/query`   → `alipay.aipay.nowpaydirect.quota.query`
- `POST /api/nowpay/quota/verify`  → `alipay.aipay.nowpaydirect.quota.verify`
- `POST /api/nowpay/quota/refresh` → `alipay.aipay.nowpaydirect.quota.refresh`

## 1. 本地联调（Mock 闭环）

```bash
cd server/nowpay
cp .env.example .env
node server.mjs
```

服务默认监听 `http://127.0.0.1:8787`。在 NeatMac「设置 → Pro 会员」点击任意商品的「支付宝购买」，会自动打开本地模拟收银台；点击「模拟支付宝支付成功」后返回 NeatMac 刷新权益，即可看到 Pro 权益立即生效并解锁全部个性图标。

## 2. 切换支付宝正式直连（Live 模式）

1. 在手机支付宝「即刻收」小程序上架商品，复制 `out_product_id` 填入 `.env` 中的 `NOWPAY_LIFETIME_PRODUCT_ID` / `NOWPAY_DURATION_PRODUCT_ID`。
2. 在 `.env` 中填入 `ALIPAY_APP_ID`、`ALIPAY_PRIVATE_KEY`（RSA2 应用私钥）和 `ALIPAY_PUBLIC_KEY`（支付宝公钥），将 `NOWPAY_MODE=live`。
3. 重启 `node server.mjs`，或部署到 Cloudflare Workers：

```bash
npx wrangler secret put ALIPAY_APP_ID
npx wrangler secret put ALIPAY_PRIVATE_KEY
npx wrangler secret put ALIPAY_PUBLIC_KEY
npx wrangler deploy
```

部署后在 NeatMac「设置 → Pro 会员 → 服务端配置」将地址更新为你的 Workers 域名即可。
