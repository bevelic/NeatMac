import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createInMemoryMockStore } from './lib/alipay-nowpay.mjs';
import { createNowPayHandler } from './lib/router.mjs';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

function loadDotEnv(envPath) {
  if (!fs.existsSync(envPath)) return;
  const lines = fs.readFileSync(envPath, 'utf8').split(/\r?\n/);
  for (const raw of lines) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq === -1) continue;
    const key = line.slice(0, eq).trim();
    let val = line.slice(eq + 1).trim();
    if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
      val = val.slice(1, -1);
    }
    if (process.env[key] === undefined) {
      process.env[key] = val;
    }
  }
}

loadDotEnv(path.join(__dirname, '.env'));

const mockStatePath = path.join(__dirname, '.mock-state.json');
let initialMockState = null;
if (fs.existsSync(mockStatePath)) {
  try {
    initialMockState = JSON.parse(fs.readFileSync(mockStatePath, 'utf8'));
  } catch {
    initialMockState = null;
  }
}

const mockStore = createInMemoryMockStore(initialMockState, (state) => {
  try {
    fs.writeFileSync(mockStatePath, JSON.stringify(state, null, 2));
  } catch {
    // ignore persistence errors in read-only dirs
  }
});

const handleRequest = createNowPayHandler(process.env, mockStore);
const port = Number(process.env.PORT || 8787);

const server = http.createServer(async (req, res) => {
  const chunks = [];
  for await (const chunk of req) {
    chunks.push(chunk);
  }
  const body = chunks.length > 0 ? Buffer.concat(chunks) : undefined;
  const fullUrl = `http://${req.headers.host || `127.0.0.1:${port}`}${req.url || '/'}`;

  const webRequest = new Request(fullUrl, {
    method: req.method,
    headers: req.headers,
    body: req.method === 'GET' || req.method === 'HEAD' ? undefined : body,
  });

  const webResponse = await handleRequest(webRequest);
  res.statusCode = webResponse.status;
  for (const [k, v] of webResponse.headers.entries()) {
    res.setHeader(k, v);
  }
  const buf = Buffer.from(await webResponse.arrayBuffer());
  res.end(buf);
});

server.listen(port, '127.0.0.1', () => {
  const mode = process.env.NOWPAY_MODE || (process.env.ALIPAY_APP_ID && process.env.ALIPAY_PRIVATE_KEY ? 'live' : 'mock');
  console.log(`[NeatMac NowPay Direct] listening on http://127.0.0.1:${port} (mode=${mode})`);
});
