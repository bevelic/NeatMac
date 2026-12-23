#!/usr/bin/env node
/**
 * NeatMac Pro 授权码管理工具（生成 / 导入 / 查询 / 修改 / 吊销 / 删除）
 *
 * 用法示例：
 *   node server/nowpay/license-cli.mjs generate --plan lifetime --count 20
 *   NOWPAY_ADMIN_TOKEN=xxx node server/nowpay/license-cli.mjs list
 *   NOWPAY_ADMIN_TOKEN=xxx node server/nowpay/license-cli.mjs create --plan year --count 5 --note "活动赠送"
 *   NOWPAY_ADMIN_TOKEN=xxx node server/nowpay/license-cli.mjs import ~/Desktop/NeatMac_推广授权码_60个.txt
 *   NOWPAY_ADMIN_TOKEN=xxx node server/nowpay/license-cli.mjs revoke NM-YEAR-XXXX-XXXX-XXXX
 *   NOWPAY_ADMIN_TOKEN=xxx node server/nowpay/license-cli.mjs update NM-YEAR-XXXX-XXXX-XXXX --note "赠张三" --max-devices 3
 *   NOWPAY_ADMIN_TOKEN=xxx node server/nowpay/license-cli.mjs delete NM-YEAR-XXXX-XXXX-XXXX
 */

import fs from 'node:fs';
import { generateLicenseKey, verifySignedLicenseKey } from './lib/license.mjs';

const BASE_URL = (process.env.NOWPAY_SERVER_URL || 'https://pay.bevelic.com').replace(/\/$/, '');
const ADMIN_TOKEN = process.env.NOWPAY_ADMIN_TOKEN || '';

function parseArgs(argv) {
  const args = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const k = a.slice(2);
      const next = argv[i + 1];
      if (next && !next.startsWith('--')) {
        args[k] = next;
        i++;
      } else {
        args[k] = true;
      }
    } else {
      args._.push(a);
    }
  }
  return args;
}

async function adminFetch(method, path, body = null) {
  if (!ADMIN_TOKEN) {
    console.error('错误：请先设置环境变量 NOWPAY_ADMIN_TOKEN（需与 Cloudflare Worker Secret 一致）');
    process.exit(1);
  }
  const res = await fetch(`${BASE_URL}${path}`, {
    method,
    headers: {
      Authorization: `Bearer ${ADMIN_TOKEN}`,
      ...(body ? { 'Content-Type': 'application/json' } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json();
  if (!res.ok) {
    console.error(`请求失败 (${res.status}):`, data);
    process.exit(1);
  }
  return data;
}

const args = parseArgs(process.argv.slice(2));
const cmd = args._[0];

if (!cmd || cmd === 'help' || args.help) {
  console.log(`NeatMac 授权码管理 CLI
命令：
  generate --plan <lifetime|year|month|week> --count <N>   本地生成签名授权码（无需联网）
  list                                                      查询线上全部授权码
  create --plan <lifetime|year|month|week> --count <N> [--note 备注] [--max-devices 3]
  import <文本文件路径> [--note 备注]                       将文本中的 NM-... 授权码批量导入云端
  update <授权码> [--status active|revoked] [--note 备注] [--max-devices 3]
  revoke <授权码>                                           一键吊销/停用授权码
  delete <授权码>                                           永久删除授权码`);
  process.exit(0);
}

if (cmd === 'generate') {
  const plan = args.plan || 'lifetime';
  const count = Number(args.count || 1);
  for (let i = 0; i < count; i++) {
    console.log(generateLicenseKey(plan));
  }
} else if (cmd === 'list') {
  const res = await adminFetch('GET', '/api/admin/licenses');
  console.table(
    (res.licenses || []).map((r) => ({
      code: r.code,
      plan: r.plan,
      status: r.status,
      devices: `${(r.boundDevices || []).length}/${r.maxDevices || 3}`,
      expiresAt: r.expiresAt ? r.expiresAt.slice(0, 10) : '永久',
      note: r.note || '',
    }))
  );
  console.log(`共 ${(res.licenses || []).length} 个授权码`);
} else if (cmd === 'create') {
  const res = await adminFetch('POST', '/api/admin/licenses', {
    plan: args.plan || 'lifetime',
    count: Number(args.count || 1),
    maxDevices: Number(args['max-devices'] || 3),
    note: args.note || '',
  });
  for (const r of res.created || []) {
    console.log(`${r.code}  (${r.plan})`);
  }
} else if (cmd === 'import') {
  const filePath = args._[1];
  if (!filePath || !fs.existsSync(filePath)) {
    console.error('请提供有效的授权码文本文件路径');
    process.exit(1);
  }
  const content = fs.readFileSync(filePath, 'utf8');
  const matches = content.match(/NM-(?:LIFE|YEAR|MON|WEEK)-[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}/g) || [];
  const validCodes = [...new Set(matches)].filter((c) => verifySignedLicenseKey(c).valid);
  const res = await adminFetch('POST', '/api/admin/licenses', {
    customCodes: validCodes,
    maxDevices: Number(args['max-devices'] || 3),
    note: args.note || '推广导入',
  });
  console.log(`已成功导入 ${(res.created || []).length} 个授权码到云端 KV`);
} else if (cmd === 'revoke') {
  const code = args._[1];
  const res = await adminFetch('PATCH', `/api/admin/licenses/${encodeURIComponent(code)}`, { status: 'revoked' });
  console.log('已吊销:', res.license?.code, res.license?.status);
} else if (cmd === 'update') {
  const code = args._[1];
  const patch = {};
  if (args.status) patch.status = args.status;
  if (args.note !== undefined) patch.note = args.note;
  if (args['max-devices'] !== undefined) patch.maxDevices = Number(args['max-devices']);
  if (args.plan) patch.plan = args.plan;
  const res = await adminFetch('PATCH', `/api/admin/licenses/${encodeURIComponent(code)}`, patch);
  console.log('已更新:', res.license);
} else if (cmd === 'delete') {
  const code = args._[1];
  await adminFetch('DELETE', `/api/admin/licenses/${encodeURIComponent(code)}`);
  console.log('已永久删除:', code);
} else {
  console.error(`未知命令: ${cmd}`);
  process.exit(1);
}
