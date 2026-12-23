import crypto from 'node:crypto';

// Shared deterministic signing key for offline + online format/HMAC verification.
// Must match `ProLicenseManager` in NeatMacCore.
const SIGNING_SALT = 'NeatMac:ProLicense:HMAC:v1:bevelic-2026';
const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // 32 chars, no 0/O/1/I

export const LICENSE_PLANS = {
  lifetime: { code: 'LIFE', label: '永久买断', durationDays: null },
  year: { code: 'YEAR', label: '年付（365天）', durationDays: 365 },
  month: { code: 'MON', label: '月付（30天）', durationDays: 30 },
  week: { code: 'WEEK', label: '周付（7天）', durationDays: 7 },
};

const CODE_TO_PLAN = {
  LIFE: 'lifetime',
  YEAR: 'year',
  MON: 'month',
  WEEK: 'week',
};

function randomChars(count) {
  const bytes = crypto.randomBytes(count);
  let out = '';
  for (let i = 0; i < count; i++) {
    out += ALPHABET[bytes[i] % ALPHABET.length];
  }
  return out;
}

export function computeLicenseSignature(planCode, bodyPart) {
  const mac = crypto
    .createHmac('sha256', SIGNING_SALT)
    .update(`${planCode}-${bodyPart}`, 'utf8')
    .digest();
  let sig = '';
  for (let i = 0; i < 4; i++) {
    sig += ALPHABET[mac[i] % ALPHABET.length];
  }
  return sig;
}

/**
 * Generates a cryptographically signed NeatMac Pro license key:
 * e.g. NM-LIFE-7K9M-2P4X-Q8FN
 */
export function generateLicenseKey(plan = 'lifetime') {
  const def = LICENSE_PLANS[plan];
  if (!def) throw new Error(`Unsupported plan: ${plan}`);
  const p1 = randomChars(4);
  const p2 = randomChars(4);
  const body = `${p1}-${p2}`;
  const sig = computeLicenseSignature(def.code, body);
  return `NM-${def.code}-${p1}-${p2}-${sig}`;
}

/**
 * Parses and verifies a signed NeatMac Pro license key.
 */
export function verifySignedLicenseKey(rawKey) {
  const clean = String(rawKey || '').trim().toUpperCase();
  const parts = clean.split('-');
  if (parts.length !== 5 || parts[0] !== 'NM') {
    return { valid: false, reason: 'INVALID_FORMAT' };
  }
  const [, planCode, p1, p2, sig] = parts;
  const plan = CODE_TO_PLAN[planCode];
  if (!plan || p1.length !== 4 || p2.length !== 4 || sig.length !== 4) {
    return { valid: false, reason: 'INVALID_FORMAT' };
  }
  const expected = computeLicenseSignature(planCode, `${p1}-${p2}`);
  if (sig !== expected) {
    return { valid: false, reason: 'INVALID_SIGNATURE' };
  }
  return {
    valid: true,
    code: clean,
    plan,
    durationDays: LICENSE_PLANS[plan].durationDays,
  };
}

/**
 * License store supporting Cloudflare KV (`env.NOWPAY_DEVICES`) or in-memory fallback.
 */
export function createLicenseStore(kvNamespace = null) {
  const mem = new Map();
  const keyFor = (code) => `license:${code.toUpperCase()}`;
  const indexKey = 'license:__index__';

  async function getIndex() {
    const raw = kvNamespace ? await kvNamespace.get(indexKey) : mem.get(indexKey);
    if (!raw) return [];
    try {
      const arr = JSON.parse(raw);
      return Array.isArray(arr) ? arr : [];
    } catch {
      return [];
    }
  }

  async function saveIndex(codes) {
    const unique = [...new Set(codes.map((c) => c.toUpperCase()))];
    const serialized = JSON.stringify(unique);
    if (kvNamespace) {
      await kvNamespace.put(indexKey, serialized);
    } else {
      mem.set(indexKey, serialized);
    }
  }

  async function getRecord(code) {
    const k = keyFor(code);
    const raw = kvNamespace ? await kvNamespace.get(k) : mem.get(k);
    if (!raw) return null;
    try {
      return JSON.parse(raw);
    } catch {
      return null;
    }
  }

  async function saveRecord(record) {
    const code = record.code.toUpperCase();
    const k = keyFor(code);
    const serialized = JSON.stringify(record);
    if (kvNamespace) {
      await kvNamespace.put(k, serialized);
    } else {
      mem.set(k, serialized);
    }
    const idx = await getIndex();
    if (!idx.includes(code)) {
      idx.push(code);
      await saveIndex(idx);
    }
    return record;
  }

  async function deleteRecord(code) {
    const upper = code.toUpperCase();
    const k = keyFor(upper);
    if (kvNamespace) {
      await kvNamespace.delete(k);
    } else {
      mem.delete(k);
    }
    const idx = await getIndex();
    await saveIndex(idx.filter((c) => c !== upper));
    return true;
  }

  return {
    async listAll() {
      const idx = await getIndex();
      const records = [];
      for (const code of idx) {
        const rec = await getRecord(code);
        if (rec) records.push(rec);
      }
      return records;
    },
    getRecord,
    async createMany({ plan = 'lifetime', count = 1, maxDevices = 3, note = '', customCodes = null }) {
      const now = new Date().toISOString();
      const created = [];
      if (Array.isArray(customCodes) && customCodes.length > 0) {
        for (const rawCode of customCodes) {
          const check = verifySignedLicenseKey(rawCode);
          const resolvedPlan = check.valid ? check.plan : plan;
          const code = String(rawCode).trim().toUpperCase();
          if (!code) continue;
          const existing = await getRecord(code);
          if (existing) {
            created.push(existing);
            continue;
          }
          const rec = {
            code,
            plan: resolvedPlan,
            durationDays: LICENSE_PLANS[resolvedPlan]?.durationDays ?? null,
            status: 'active',
            maxDevices: Number(maxDevices || 3),
            note: String(note || ''),
            boundDevices: [],
            activatedAt: null,
            expiresAt: null,
            createdAt: now,
          };
          await saveRecord(rec);
          created.push(rec);
        }
        return created;
      }

      const n = Math.min(200, Math.max(1, Number(count || 1)));
      for (let i = 0; i < n; i++) {
        const code = generateLicenseKey(plan);
        const rec = {
          code,
          plan,
          durationDays: LICENSE_PLANS[plan]?.durationDays ?? null,
          status: 'active',
          maxDevices: Number(maxDevices || 3),
          note: String(note || ''),
          boundDevices: [],
          activatedAt: null,
          expiresAt: null,
          createdAt: now,
        };
        await saveRecord(rec);
        created.push(rec);
      }
      return created;
    },
    async updateRecord(code, patch = {}) {
      const rec = await getRecord(code);
      if (!rec) return null;
      if (patch.status === 'active' || patch.status === 'revoked') rec.status = patch.status;
      if (patch.note !== undefined) rec.note = String(patch.note);
      if (patch.maxDevices !== undefined) rec.maxDevices = Math.max(1, Number(patch.maxDevices));
      if (patch.expiresAt !== undefined) rec.expiresAt = patch.expiresAt;
      if (patch.plan && LICENSE_PLANS[patch.plan]) {
        rec.plan = patch.plan;
        rec.durationDays = LICENSE_PLANS[patch.plan].durationDays;
      }
      rec.updatedAt = new Date().toISOString();
      return saveRecord(rec);
    },
    deleteRecord,
    async activateForDevice({ code, deviceId, deviceName }) {
      const upper = String(code || '').trim().toUpperCase();
      const rec = await getRecord(upper);
      const signed = verifySignedLicenseKey(upper);

      // If not yet imported in KV, allow valid signed keys to auto-register on first redemption
      let target = rec;
      if (!target) {
        if (!signed.valid) {
          return { ok: false, error: '无效的授权码，请检查拼写后重试' };
        }
        target = {
          code: upper,
          plan: signed.plan,
          durationDays: signed.durationDays,
          status: 'active',
          maxDevices: 3,
          note: 'auto-registered',
          boundDevices: [],
          activatedAt: null,
          expiresAt: null,
          createdAt: new Date().toISOString(),
        };
      }

      if (target.status !== 'active') {
        return { ok: false, error: '该授权码已被停用或吊销' };
      }

      const now = new Date();
      if (!target.activatedAt) {
        target.activatedAt = now.toISOString();
        if (target.durationDays) {
          target.expiresAt = new Date(now.getTime() + target.durationDays * 86400 * 1000).toISOString();
        }
      }

      if (target.expiresAt && new Date(target.expiresAt).getTime() <= now.getTime()) {
        return { ok: false, error: '该授权码已过期' };
      }

      const list = Array.isArray(target.boundDevices) ? [...target.boundDevices] : [];
      if (deviceId) {
        const idx = list.findIndex((d) => d.deviceId === deviceId);
        if (idx !== -1) {
          list[idx] = { ...list[idx], deviceName: deviceName || list[idx].deviceName || 'Mac', lastSeenAt: now.toISOString() };
        } else {
          if (list.length >= (target.maxDevices || 3)) {
            return {
              ok: false,
              deviceLimitExceeded: true,
              maxDevices: target.maxDevices || 3,
              boundDevices: list,
              error: `该授权码已达到最多 ${target.maxDevices || 3} 台设备上限，请先解绑旧设备`,
            };
          }
          list.push({
            deviceId,
            deviceName: deviceName || 'Mac',
            boundAt: now.toISOString(),
            lastSeenAt: now.toISOString(),
          });
        }
        target.boundDevices = list;
      }

      await saveRecord(target);
      return {
        ok: true,
        code: target.code,
        plan: target.plan,
        activatedAt: target.activatedAt,
        expiresAt: target.expiresAt,
        maxDevices: target.maxDevices || 3,
        boundDevices: target.boundDevices,
      };
    },
    async unbindDevice({ code, deviceId }) {
      const rec = await getRecord(code);
      if (!rec) return { ok: false, error: '未找到该授权码' };
      rec.boundDevices = (rec.boundDevices || []).filter((d) => d.deviceId !== deviceId);
      await saveRecord(rec);
      return { ok: true, maxDevices: rec.maxDevices || 3, boundDevices: rec.boundDevices };
    },
  };
}
