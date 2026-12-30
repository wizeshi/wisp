import crypto from 'node:crypto';
import { gunzipSync } from 'node:zlib';
import { getQuickJS, type QuickJSContext, type QuickJSHandle, type QuickJSRuntime } from 'quickjs-emscripten';
import { CartridgeManifest, deriveAllowedServices } from '../schemas/manifest.js';

export interface MockFetchRule {
  url: string;
  method?: string;
  match?: 'exact' | 'includes' | 'regex';
  status?: number;
  headers?: Record<string, string>;
  body: unknown;
}

export interface MockLocaleInfo {
  tag?: string;
  language?: string;
  region?: string;
  market?: string;
  timezone?: string;
  acceptLanguage?: string;
  systemTag?: string;
  isRtl?: boolean;
}

export interface MockFixtureFile {
  mockFetch?: MockFetchRule[];
  sessions?: Record<string, Record<string, unknown>>;
  storage?: Record<string, unknown>;
  audioKeys?: Record<string, { keyHex: string; [key: string]: unknown }>;
  promptInputs?: Record<string, Record<string, string>>;
  loginResult?: Record<string, unknown>;
  endpoints?: Record<string, unknown[]>;
  locale?: MockLocaleInfo;
}

export interface CapturedFetchCall {
  url: string;
  method: string;
  headers: Record<string, string>;
  body?: string;
  bodyBase64?: string;
}

export interface CapturedWsSent {
  wsId: number;
  data?: string;
  dataBase64?: string;
}

export interface QuickJSRunOptions {
  manifest: CartridgeManifest;
  code: string;
  filename?: string;
  mockFixtures?: MockFixtureFile;
  live?: boolean;
  timeoutMs?: number;
  strictScoping?: boolean;
  logs?: string[];
  sharedSessionStore?: Map<string, Record<string, unknown>>;
  onFetch?: (call: CapturedFetchCall) => void;
  onHandoffEvent?: (event: unknown) => void;
  onWsConnect?: (url: string, headers: Record<string, string>, wsId: number) => void;
  onWsSend?: (sent: CapturedWsSent) => void;
  onWsClose?: (wsId: number, code?: number, reason?: string) => void;
  authDelegate?: (
    serviceId: string,
    forceRefresh: boolean,
  ) => Promise<Record<string, unknown> | null | undefined>;
}

export interface LoadedCartridgeSandbox {
  exportedKeys: string[];
  invoke(endpoint: string, args?: unknown[]): Promise<unknown>;
  emitWsEvent(wsId: number, event: Record<string, unknown>): void;
  setLocale(next: MockLocaleInfo): void;
  dispose(): void;
}

function base32Decode(input: string): Buffer {
  const alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  const cleaned = input.toUpperCase().replace(/=+$/, '').replace(/\s+/g, '');
  let bits = 0;
  let value = 0;
  const out: number[] = [];
  for (const ch of cleaned) {
    const idx = alphabet.indexOf(ch);
    if (idx === -1) continue;
    value = (value << 5) | idx;
    bits += 5;
    if (bits >= 8) {
      out.push((value >>> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return Buffer.from(out);
}

function computeTotp(base32Secret: string, stepSeconds = 30, digits = 6): string {
  const key = base32Decode(base32Secret);
  const counter = Math.floor(Date.now() / 1000 / stepSeconds);
  const msg = Buffer.alloc(8);
  msg.writeBigUInt64BE(BigInt(counter));
  const hmac = crypto.createHmac('sha1', key).update(msg).digest();
  const offset = hmac[hmac.length - 1] & 0x0f;
  const code =
    (((hmac[offset] & 0x7f) << 24) |
      ((hmac[offset + 1] & 0xff) << 16) |
      ((hmac[offset + 2] & 0xff) << 8) |
      (hmac[offset + 3] & 0xff)) %
    10 ** digits;
  return String(code).padStart(digits, '0');
}

function matchMockFetch(
  rules: MockFetchRule[] | undefined,
  url: string,
  method: string,
): MockFetchRule | undefined {
  if (!rules) return undefined;
  const normMethod = method.toUpperCase();
  for (const rule of rules) {
    if (rule.method && rule.method.toUpperCase() !== normMethod) continue;
    const mode = rule.match ?? 'includes';
    if (mode === 'exact' && url === rule.url) return rule;
    if (mode === 'includes' && url.includes(rule.url)) return rule;
    if (mode === 'regex' && new RegExp(rule.url).test(url)) return rule;
  }
  return undefined;
}

function marshalJsToQuickJS(ctx: QuickJSContext, value: unknown): QuickJSHandle {
  if (value === null) return ctx.null;
  if (value === undefined) return ctx.undefined;
  if (typeof value === 'boolean') return value ? ctx.true : ctx.false;
  if (typeof value === 'number') return ctx.newNumber(value);
  if (typeof value === 'string') return ctx.newString(value);
  if (Array.isArray(value)) {
    const arr = ctx.newArray();
    for (let i = 0; i < value.length; i++) {
      const h = marshalJsToQuickJS(ctx, value[i]);
      ctx.setProp(arr, i, h);
      h.dispose();
    }
    return arr;
  }
  if (typeof value === 'object') {
    const obj = ctx.newObject();
    for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
      if (v === undefined) continue;
      const h = marshalJsToQuickJS(ctx, v);
      ctx.setProp(obj, k, h);
      h.dispose();
    }
    return obj;
  }
  return ctx.undefined;
}

const SANDBOX_PRELUDE = `
(function() {
  const __chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
  globalThis.btoa = function(input) {
    const str = String(input);
    let output = '';
    for (let block = 0, charCode, i = 0, map = __chars;
         str.charAt(i | 0) || ((map = '='), i % 1);
         output += map.charAt(63 & (block >> (8 - (i % 1) * 8)))) {
      charCode = str.charCodeAt((i += 3 / 4));
      if (charCode > 0xff) {
        throw new Error('btoa failed: string contains non-Latin1 character');
      }
      block = (block << 8) | charCode;
    }
    return output;
  };
  globalThis.atob = function(input) {
    const str = String(input).replace(/=+$/, '');
    let output = '';
    for (let bc = 0, bs = 0, buffer, i = 0;
         (buffer = str.charAt(i++));
         ~buffer && ((bs = bc % 4 ? bs * 64 + buffer : buffer), bc++ % 4)
           ? (output += String.fromCharCode(255 & (bs >> ((-2 * bc) & 6))))
           : 0) {
      buffer = __chars.indexOf(buffer);
    }
    return output;
  };

  class SimpleTextEncoder {
    encode(str = '') {
      const utf8 = unescape(encodeURIComponent(String(str)));
      const arr = new Uint8Array(utf8.length);
      for (let i = 0; i < utf8.length; i++) arr[i] = utf8.charCodeAt(i);
      return arr;
    }
  }
  class SimpleTextDecoder {
    decode(arr) {
      if (!arr) return '';
      const bytes = arr instanceof Uint8Array ? arr : new Uint8Array(arr);
      let s = '';
      for (let i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
      try { return decodeURIComponent(escape(s)); } catch (_) { return s; }
    }
  }
  globalThis.TextEncoder = SimpleTextEncoder;
  globalThis.TextDecoder = SimpleTextDecoder;

  class SimpleURLSearchParams {
    constructor(init) {
      this._entries = [];
      if (typeof init === 'string') {
        const clean = init.startsWith('?') ? init.slice(1) : init;
        if (clean) {
          for (const pair of clean.split('&')) {
            const idx = pair.indexOf('=');
            if (idx === -1) this._entries.push([decodeURIComponent(pair), '']);
            else this._entries.push([
              decodeURIComponent(pair.slice(0, idx).replace(/\\+/g, ' ')),
              decodeURIComponent(pair.slice(idx + 1).replace(/\\+/g, ' ')),
            ]);
          }
        }
      } else if (init && typeof init === 'object') {
        for (const [k, v] of Object.entries(init)) {
          if (v !== undefined) this._entries.push([String(k), String(v)]);
        }
      }
    }
    set(k, v) {
      const ks = String(k);
      this._entries = this._entries.filter(([ek]) => ek !== ks);
      this._entries.push([ks, String(v)]);
    }
    append(k, v) { this._entries.push([String(k), String(v)]); }
    get(k) { const found = this._entries.find(([ek]) => ek === String(k)); return found ? found[1] : null; }
    has(k) { return this._entries.some(([ek]) => ek === String(k)); }
    toString() {
      return this._entries
        .map(([k, v]) => encodeURIComponent(k) + '=' + encodeURIComponent(v))
        .join('&');
    }
  }
  globalThis.URLSearchParams = SimpleURLSearchParams;

  class SimpleURL {
    constructor(raw, base) {
      const full = base && !/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(raw)
        ? String(base).replace(/\\/$/, '') + '/' + String(raw).replace(/^\\//, '')
        : String(raw);
      const m = full.match(/^([a-zA-Z][a-zA-Z0-9+.-]*):\\/\\/([^/?#]+)([^?#]*)(\\?[^#]*)?(#.*)?$/);
      if (!m) throw new Error('Invalid URL: ' + full);
      this.protocol = m[1] + ':';
      this.host = m[2];
      const hostParts = m[2].split(':');
      this.hostname = hostParts[0];
      this.port = hostParts[1] || '';
      this.origin = this.protocol + '//' + this.host;
      this.pathname = m[3] || '/';
      this.searchParams = new SimpleURLSearchParams(m[4] || '');
      this.hash = m[5] || '';
    }
    get search() {
      const s = this.searchParams.toString();
      return s ? '?' + s : '';
    }
    get href() {
      return this.origin + this.pathname + this.search + this.hash;
    }
    toString() { return this.href; }
  }
  globalThis.URL = SimpleURL;
})();
`;

export async function loadCartridgeInQuickJS(
  options: QuickJSRunOptions,
): Promise<LoadedCartridgeSandbox> {
  const QuickJS = await getQuickJS();
  const runtime: QuickJSRuntime = QuickJS.newRuntime();
  const ctx: QuickJSContext = runtime.newContext();
  const timeoutMs = options.timeoutMs ?? 15000;
  const strictScoping = options.strictScoping ?? true;
  const cartridgeKey = `${options.manifest.type}/${options.manifest.id}`;
  const allowedServices = deriveAllowedServices(options.manifest);

  const storageStore = new Map<string, unknown>(
    Object.entries(options.mockFixtures?.storage ?? {}),
  );
  const sessionStore =
    options.sharedSessionStore ??
    new Map<string, Record<string, unknown>>(
      Object.entries(options.mockFixtures?.sessions ?? {}).map(([k, v]) => [k.toLowerCase(), v]),
    );
  const logs = options.logs ?? [];
  const activeTimers = new Set<ReturnType<typeof setTimeout>>();

  function flushJobs() {
    let safety = 0;
    while (runtime.hasPendingJob()) {
      const res = runtime.executePendingJobs();
      if (res.error) {
        const err = ctx.dump(res.error);
        res.error.dispose();
        throw new Error(typeof err === 'object' && err && 'message' in err ? String((err as any).message) : String(err));
      }
      if (++safety > 1000) break;
    }
  }

  function assertServiceAllowed(serviceId: string): string {
    const norm = String(serviceId ?? '').trim().toLowerCase();
    if (!norm) {
      throw new Error('Permission denied: missing serviceId.');
    }
    if (strictScoping && !allowedServices.has(norm)) {
      throw new Error(
        `Permission denied: cartridge "${cartridgeKey}" cannot access service "${norm}". Declare it via "service" or "dependencies" in manifest.json.`,
      );
    }
    return norm;
  }

  function registerAsyncHostMethod(
    target: QuickJSHandle,
    name: string,
    handler: (...args: unknown[]) => Promise<unknown>,
  ) {
    const fn = ctx.newFunction(name, (...argHandles) => {
      const jsArgs = argHandles.map((h) => ctx.dump(h));
      const deferred = ctx.newPromise();
      handler(...jsArgs)
        .then((res) => {
          const h = marshalJsToQuickJS(ctx, res);
          deferred.resolve(h);
          h.dispose();
          flushJobs();
        })
        .catch((err) => {
          const msg = err instanceof Error ? err.message : String(err);
          const errHandle = ctx.newError(msg);
          deferred.reject(errHandle);
          errHandle.dispose();
          flushJobs();
        });
      return deferred.handle;
    });
    ctx.setProp(target, name, fn);
    fn.dispose();
  }

  function unwrapEval(code: string, filename = 'prelude.js') {
    const res = ctx.evalCode(code, filename);
    if (res.error) {
      const dumped = ctx.dump(res.error);
      res.error.dispose();
      const msg =
        typeof dumped === 'object' && dumped && 'message' in dumped
          ? `${(dumped as any).message}\n${(dumped as any).stack ?? ''}`
          : String(dumped);
      throw new Error(msg.trim());
    }
    const val = res.value;
    flushJobs();
    return val;
  }

  // Install console + timers + prelude
  const consoleObj = ctx.newObject();
  for (const level of ['log', 'warn', 'error', 'info', 'debug']) {
    const fn = ctx.newFunction(level, (...args) => {
      const rendered = args.map((a) => {
        const d = ctx.dump(a);
        return typeof d === 'string' ? d : JSON.stringify(d);
      });
      logs.push(`[${level}] ${rendered.join(' ')}`);
    });
    ctx.setProp(consoleObj, level, fn);
    fn.dispose();
  }
  ctx.setProp(ctx.global, 'console', consoleObj);
  consoleObj.dispose();

  let nextTimerId = 1;
  const pendingTimerCallbacks = new Map<number, { fn: QuickJSHandle; handle: ReturnType<typeof setTimeout> }>();
  const setTimeoutFn = ctx.newFunction('setTimeout', (cbHandle, delayHandle) => {
    const id = nextTimerId++;
    const ms = Math.max(0, Number(ctx.dump(delayHandle) ?? 0));
    const dup = cbHandle.dup();
    const timer = setTimeout(() => {
      pendingTimerCallbacks.delete(id);
      activeTimers.delete(timer);
      try {
        const callRes = ctx.callFunction(dup, ctx.undefined);
        if (callRes.error) {
          callRes.error.dispose();
        } else {
          callRes.value.dispose();
        }
        flushJobs();
      } finally {
        dup.dispose();
      }
    }, ms);
    activeTimers.add(timer);
    pendingTimerCallbacks.set(id, { fn: dup, handle: timer });
    return ctx.newNumber(id);
  });
  ctx.setProp(ctx.global, 'setTimeout', setTimeoutFn);
  setTimeoutFn.dispose();

  const clearTimeoutFn = ctx.newFunction('clearTimeout', (idHandle) => {
    const id = Number(ctx.dump(idHandle));
    const entry = pendingTimerCallbacks.get(id);
    if (entry) {
      clearTimeout(entry.handle);
      activeTimers.delete(entry.handle);
      entry.fn.dispose();
      pendingTimerCallbacks.delete(id);
    }
  });
  ctx.setProp(ctx.global, 'clearTimeout', clearTimeoutFn);
  clearTimeoutFn.dispose();

  unwrapEval(SANDBOX_PRELUDE, 'sandbox-prelude.js').dispose();

  // Module / exports CJS envelope
  unwrapEval(`var exports = {}; var module = { exports: exports };`, 'cjs-env.js').dispose();

  // Build wisp.* host object
  const wispObj = ctx.newObject();

  registerAsyncHostMethod(wispObj, 'fetch', async (urlRaw, optsRaw) => {
    const url = String(urlRaw ?? '');
    const opts = (optsRaw && typeof optsRaw === 'object' ? optsRaw : {}) as Record<string, unknown>;
    const method = String(opts.method ?? 'GET').toUpperCase();
    const headers: Record<string, string> = {};
    if (opts.headers && typeof opts.headers === 'object') {
      for (const [k, v] of Object.entries(opts.headers as Record<string, unknown>)) {
        headers[k] = String(v);
      }
    }
    const bodyBase64 = typeof opts.bodyBase64 === 'string' ? opts.bodyBase64 : undefined;
    const bodyStrArg =
      !bodyBase64 && opts.body !== undefined && opts.body !== null
        ? String(opts.body)
        : undefined;
    options.onFetch?.({
      url,
      method,
      headers,
      body: bodyStrArg,
      bodyBase64,
    });
    const mockMatch = matchMockFetch(options.mockFixtures?.mockFetch, url, method);
    if (mockMatch) {
      const bodyStr =
        typeof mockMatch.body === 'string' ? mockMatch.body : JSON.stringify(mockMatch.body);
      const status = mockMatch.status ?? 200;
      return {
        status,
        ok: status >= 200 && status < 300,
        headers: mockMatch.headers ?? { 'content-type': 'application/json' },
        body: bodyStr,
      };
    }
    if (!options.live) {
      throw new Error(
        `Network access disabled in mock test mode for URL: ${method} ${url}. Add a "mockFetch" rule or pass --live.`,
      );
    }
    const res = await fetch(url, {
      method,
      headers,
      body: bodyBase64 ? Buffer.from(bodyBase64, 'base64') : bodyStrArg,
      signal: AbortSignal.timeout(timeoutMs),
    });
    const text = await res.text();
    const resHeaders: Record<string, string> = {};
    res.headers.forEach((v, k) => {
      resHeaders[k] = v;
    });
    return {
      status: res.status,
      ok: res.ok,
      headers: resHeaders,
      body: text,
    };
  });

  // Wrap wisp.fetch inside JS so .text() / .json() methods exist on response
  const storageObj = ctx.newObject();
  registerAsyncHostMethod(storageObj, 'get', async (key) => {
    return storageStore.has(String(key)) ? storageStore.get(String(key)) : null;
  });
  registerAsyncHostMethod(storageObj, 'set', async (key, value) => {
    storageStore.set(String(key), value);
    return true;
  });
  registerAsyncHostMethod(storageObj, 'delete', async (key) => {
    storageStore.delete(String(key));
    return true;
  });
  ctx.setProp(wispObj, 'storage', storageObj);
  storageObj.dispose();

  const serviceObj = ctx.newObject();
  registerAsyncHostMethod(serviceObj, 'getSession', async (serviceId) => {
    const norm = assertServiceAllowed(String(serviceId ?? ''));
    return sessionStore.get(norm) ?? null;
  });
  registerAsyncHostMethod(serviceObj, 'setSession', async (serviceId, session) => {
    const norm = assertServiceAllowed(String(serviceId ?? ''));
    if (session && typeof session === 'object') {
      sessionStore.set(norm, session as Record<string, unknown>);
    }
    return true;
  });
  registerAsyncHostMethod(serviceObj, 'clearSession', async (serviceId) => {
    const norm = assertServiceAllowed(String(serviceId ?? ''));
    sessionStore.delete(norm);
    return true;
  });
  ctx.setProp(wispObj, 'service', serviceObj);
  serviceObj.dispose();

  const authObj = ctx.newObject();
  registerAsyncHostMethod(authObj, 'getTokens', async (opts) => {
    const rec = (opts && typeof opts === 'object' ? opts : {}) as Record<string, unknown>;
    const serviceId = String(rec.serviceId ?? options.manifest.service ?? options.manifest.id);
    const norm = assertServiceAllowed(serviceId);
    if (options.authDelegate) {
      const delegated = await options.authDelegate(norm, Boolean(rec.forceRefresh));
      if (delegated !== undefined) {
        return delegated;
      }
    }
    return sessionStore.get(norm) ?? null;
  });
  registerAsyncHostMethod(authObj, 'promptInput', async (opts) => {
    const rec = (opts && typeof opts === 'object' ? opts : {}) as Record<string, unknown>;
    const key = String(rec.title ?? 'default');
    return options.mockFixtures?.promptInputs?.[key] ?? options.mockFixtures?.promptInputs?.default ?? null;
  });
  registerAsyncHostMethod(authObj, 'openLogin', async () => {
    return options.mockFixtures?.loginResult ?? null;
  });
  registerAsyncHostMethod(authObj, 'login', async (serviceId) => {
    assertServiceAllowed(String(serviceId ?? options.manifest.service ?? options.manifest.id));
    return true;
  });
  registerAsyncHostMethod(authObj, 'logout', async (serviceId) => {
    const norm = assertServiceAllowed(String(serviceId ?? options.manifest.service ?? options.manifest.id));
    sessionStore.delete(norm);
    return true;
  });
  ctx.setProp(wispObj, 'auth', authObj);
  authObj.dispose();

  const spotifyObj = ctx.newObject();
  registerAsyncHostMethod(spotifyObj, 'getTokens', async (forceRefresh) => {
    assertServiceAllowed('spotify');
    if (options.authDelegate) {
      const delegated = await options.authDelegate('spotify', Boolean(forceRefresh));
      if (delegated !== undefined) {
        return delegated;
      }
    }
    return sessionStore.get('spotify') ?? null;
  });
  ctx.setProp(wispObj, 'spotify', spotifyObj);
  spotifyObj.dispose();

  const cryptoObj = ctx.newObject();
  registerAsyncHostMethod(cryptoObj, 'randomHex', async (bytes) => {
    return crypto.randomBytes(Math.max(1, Number(bytes ?? 16))).toString('hex');
  });
  registerAsyncHostMethod(cryptoObj, 'totp', async (secret, opts) => {
    const rec = (opts && typeof opts === 'object' ? opts : {}) as Record<string, unknown>;
    return computeTotp(String(secret ?? ''), Number(rec.stepSeconds ?? 30), Number(rec.digits ?? 6));
  });
  registerAsyncHostMethod(cryptoObj, 'md5', async (input) => {
    return crypto.createHash('md5').update(String(input ?? ''), 'utf8').digest('hex');
  });
  registerAsyncHostMethod(cryptoObj, 'sha1', async (input) => {
    return crypto.createHash('sha1').update(String(input ?? ''), 'utf8').digest('hex');
  });
  registerAsyncHostMethod(cryptoObj, 'sha1BytesRaw', async (dataB64) => {
    const buf = dataB64 ? Buffer.from(String(dataB64), 'base64') : Buffer.alloc(0);
    return crypto.createHash('sha1').update(buf).digest('base64');
  });
  registerAsyncHostMethod(cryptoObj, 'gunzipRaw', async (dataB64) => {
    const buf = dataB64 ? Buffer.from(String(dataB64), 'base64') : Buffer.alloc(0);
    return gunzipSync(buf).toString('base64');
  });
  registerAsyncHostMethod(cryptoObj, 'sha256', async (input) => {
    return crypto.createHash('sha256').update(String(input ?? ''), 'utf8').digest('hex');
  });
  registerAsyncHostMethod(cryptoObj, 'hmacSha256', async (key, data) => {
    return crypto.createHmac('sha256', String(key ?? '')).update(String(data ?? ''), 'utf8').digest('hex');
  });
  registerAsyncHostMethod(cryptoObj, 'generateP256KeyPair', async () => {
    const { publicKey, privateKey } = crypto.generateKeyPairSync('ec', { namedCurve: 'prime256v1' });
    const pubJwk = publicKey.export({ format: 'jwk' }) as { x: string; y: string; d?: string };
    const privJwk = privateKey.export({ format: 'jwk' }) as { d: string };
    const xBuf = Buffer.from(pubJwk.x, 'base64url');
    const yBuf = Buffer.from(pubJwk.y, 'base64url');
    const dBuf = Buffer.from(privJwk.d, 'base64url');
    const spki = publicKey.export({ format: 'der', type: 'spki' }) as Buffer;
    return {
      publicKeyHex: Buffer.concat([Buffer.from([0x04]), xBuf, yBuf]).toString('hex'),
      privateKeyHex: dBuf.toString('hex'),
      publicKeySpkiB64: spki.toString('base64'),
    };
  });
  registerAsyncHostMethod(cryptoObj, 'decryptEcdhAesGcm', async (paramsRaw) => {
    const params = (paramsRaw ?? {}) as Record<string, unknown>;
    const clientPrivHex = String(params.clientPrivHex ?? '');
    const serverPubKey = String(params.serverPubKey ?? '');
    const bodyB64 = String(params.bodyB64 ?? '');
    const salt = String(params.salt ?? '');
    const info = String(params.info ?? '');
    const aad = String(params.aad ?? '');
    const shouldGunzip = params.gunzip !== false;
    const shouldParseJson = params.parseJson !== false;

    const ecdh = crypto.createECDH('prime256v1');
    ecdh.setPrivateKey(Buffer.from(clientPrivHex, 'hex'));
    const serverBuf = Buffer.from(serverPubKey, serverPubKey.startsWith('04') ? 'hex' : 'base64');
    const shared = ecdh.computeSecret(serverBuf);
    const derived = Buffer.from(
      crypto.hkdfSync('sha256', shared, Buffer.from(salt, 'utf8'), Buffer.from(info, 'utf8'), 32),
    );
    const bodyBytes = Buffer.from(bodyB64, 'base64');
    const iv = bodyBytes.subarray(0, 12);
    const tag = bodyBytes.subarray(bodyBytes.length - 16);
    const ciphertext = bodyBytes.subarray(12, bodyBytes.length - 16);
    const decipher = crypto.createDecipheriv('aes-256-gcm', derived, iv);
    if (aad) decipher.setAAD(Buffer.from(aad, 'utf8'));
    decipher.setAuthTag(tag);
    let plain = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
    if (shouldGunzip && plain.length >= 2 && plain[0] === 0x1f && plain[1] === 0x8b) {
      plain = gunzipSync(plain);
    }
    const text = plain.toString('utf8');
    return shouldParseJson ? JSON.parse(text) : text;
  });
  ctx.setProp(wispObj, 'crypto', cryptoObj);
  cryptoObj.dispose();

  const audioObj = ctx.newObject();
  registerAsyncHostMethod(audioObj, 'resolveKey', async (paramsRaw) => {
    const params = (paramsRaw ?? {}) as Record<string, unknown>;
    const key = String(params.fileId ?? params.trackId ?? 'default');
    const mockKey =
      options.mockFixtures?.audioKeys?.[key] ?? options.mockFixtures?.audioKeys?.default;
    if (!mockKey) {
      throw new Error(
        `No mock audio decryption key found for "${key}". Add "audioKeys.${key}" in mock fixtures.`,
      );
    }
    return mockKey;
  });
  ctx.setProp(wispObj, 'audio', audioObj);
  audioObj.dispose();

  const handoffObj = ctx.newObject();
  const emitHandoffFn = ctx.newFunction('emit', (eventHandle) => {
    const evt = ctx.dump(eventHandle);
    options.onHandoffEvent?.(evt);
  });
  ctx.setProp(handoffObj, 'emit', emitHandoffFn);
  emitHandoffFn.dispose();
  ctx.setProp(wispObj, 'handoff', handoffObj);
  handoffObj.dispose();

  let nextWsId = 1;
  const wsObj = ctx.newObject();
  registerAsyncHostMethod(wsObj, 'connectRaw', async (urlRaw, headersRaw) => {
    const url = String(urlRaw ?? '');
    const headers: Record<string, string> = {};
    if (headersRaw && typeof headersRaw === 'object') {
      for (const [k, v] of Object.entries(headersRaw as Record<string, unknown>)) {
        headers[k] = String(v);
      }
    }
    const wsId = nextWsId++;
    options.onWsConnect?.(url, headers, wsId);
    return wsId;
  });
  registerAsyncHostMethod(wsObj, 'sendRaw', async (wsIdRaw, dataRaw, dataB64Raw) => {
    const wsId = Number(wsIdRaw ?? -1);
    options.onWsSend?.({
      wsId,
      data: typeof dataRaw === 'string' ? dataRaw : undefined,
      dataBase64: typeof dataB64Raw === 'string' ? dataB64Raw : undefined,
    });
    return true;
  });
  registerAsyncHostMethod(wsObj, 'closeRaw', async (wsIdRaw, codeRaw, reasonRaw) => {
    const wsId = Number(wsIdRaw ?? -1);
    const code = typeof codeRaw === 'number' ? codeRaw : undefined;
    const reason = typeof reasonRaw === 'string' ? reasonRaw : undefined;
    options.onWsClose?.(wsId, code, reason);
    return true;
  });
  ctx.setProp(wispObj, 'ws', wsObj);
  wsObj.dispose();

  ctx.setProp(ctx.global, 'wisp', wispObj);
  wispObj.dispose();

  // Add ergonomic JS wrappers around wisp.fetch, wisp.crypto.sha1Bytes, and wisp.service.withRefreshLock
  unwrapEval(
    `
    (function() {
      function bytesToB64(input) {
        if (!input) return '';
        var bytes = input instanceof Uint8Array ? input : new Uint8Array(input);
        var parts = [];
        for (var i = 0; i < bytes.length; i++) parts.push(String.fromCharCode(bytes[i] & 0xff));
        return btoa(parts.join(''));
      }
      function b64ToBytes(b64) {
        if (!b64) return new Uint8Array(0);
        var bin = atob(b64);
        var out = new Uint8Array(bin.length);
        for (var i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i) & 0xff;
        return out;
      }
      const rawFetch = wisp.fetch;
      wisp.fetch = async function(url, options) {
        const opts = Object.assign({}, options || {});
        if (opts.body instanceof Uint8Array || ArrayBuffer.isView(opts.body)) {
          opts.bodyBase64 = bytesToB64(new Uint8Array(opts.body.buffer, opts.body.byteOffset, opts.body.byteLength));
          delete opts.body;
        }
        const res = await rawFetch(url, opts);
        return {
          status: res.status,
          ok: res.ok,
          headers: res.headers || {},
          body: res.body || '',
          text() { return res.body || ''; },
          json() { return JSON.parse(res.body || 'null'); },
        };
      };
      const rawSha1Bytes = wisp.crypto.sha1BytesRaw;
      wisp.crypto.sha1Bytes = async function(data) {
        const b64 = typeof data === 'string'
          ? btoa(unescape(encodeURIComponent(data)))
          : bytesToB64(data);
        const digestB64 = await rawSha1Bytes(b64);
        return b64ToBytes(digestB64);
      };
      const rawGunzip = wisp.crypto.gunzipRaw;
      wisp.crypto.gunzip = async function(data) {
        const b64 = typeof data === 'string' ? data : bytesToB64(data);
        const outB64 = await rawGunzip(b64);
        return b64ToBytes(outB64);
      };
      globalThis.__wisp_ws_listeners = {};
      globalThis.__wisp_dispatch_ws_event = function(wsId, evt) {
        const list = globalThis.__wisp_ws_listeners[wsId];
        if (!list) return;
        for (const fn of list.slice()) {
          try { fn(evt); } catch (e) { console.error('ws listener error: ' + e); }
        }
        if (evt && evt.type === 'close') {
          delete globalThis.__wisp_ws_listeners[wsId];
        }
      };
      const rawWsConnect = wisp.ws.connectRaw;
      const rawWsSend = wisp.ws.sendRaw;
      const rawWsClose = wisp.ws.closeRaw;
      wisp.ws.onEvent = function(wsId, listener) {
        if (typeof listener !== 'function') return function() {};
        const list = globalThis.__wisp_ws_listeners[wsId] || (globalThis.__wisp_ws_listeners[wsId] = []);
        list.push(listener);
        return function() {
          const cur = globalThis.__wisp_ws_listeners[wsId];
          if (!cur) return;
          const idx = cur.indexOf(listener);
          if (idx >= 0) cur.splice(idx, 1);
        };
      };
      wisp.ws.connect = async function(url, options) {
        const opts = options || {};
        const wsId = await rawWsConnect(String(url || ''), opts.headers || {});
        if (typeof opts.onEvent === 'function' && wsId > 0) {
          wisp.ws.onEvent(wsId, opts.onEvent);
        }
        return wsId;
      };
      wisp.ws.send = async function(wsId, data) {
        const isBinary = data instanceof Uint8Array || ArrayBuffer.isView(data);
        if (isBinary) {
          const b64 = bytesToB64(new Uint8Array(data.buffer, data.byteOffset, data.byteLength));
          return await rawWsSend(Number(wsId), null, b64);
        }
        return await rawWsSend(Number(wsId), String(data ?? ''), null);
      };
      wisp.ws.close = async function(wsId, code, reason) {
        return await rawWsClose(Number(wsId), code ?? null, reason ?? null);
      };
      wisp.service.withRefreshLock = async function(_serviceId, fn) {
        return await fn();
      };
      globalThis.__wisp_locale = ${JSON.stringify({
        tag: options.mockFixtures?.locale?.tag ?? 'en-US',
        language: options.mockFixtures?.locale?.language ?? 'en',
        region: options.mockFixtures?.locale?.region ?? 'US',
        market: options.mockFixtures?.locale?.market ?? '',
        timezone: options.mockFixtures?.locale?.timezone ?? 'UTC',
        acceptLanguage: options.mockFixtures?.locale?.acceptLanguage ?? 'en-US,en;q=0.9',
        systemTag: options.mockFixtures?.locale?.systemTag ?? 'en-US',
        isRtl: Boolean(options.mockFixtures?.locale?.isRtl),
      })};
      globalThis.__wisp_locale_listeners = [];
      globalThis.__wisp_set_locale = function(next) {
        if (!next || typeof next !== 'object') return;
        globalThis.__wisp_locale = {
          tag: String(next.tag ?? globalThis.__wisp_locale.tag ?? 'en-US'),
          language: String(next.language ?? globalThis.__wisp_locale.language ?? 'en'),
          region: String(next.region ?? globalThis.__wisp_locale.region ?? ''),
          market: String(next.market ?? globalThis.__wisp_locale.market ?? ''),
          timezone: String(next.timezone ?? globalThis.__wisp_locale.timezone ?? 'UTC'),
          acceptLanguage: String(next.acceptLanguage ?? globalThis.__wisp_locale.acceptLanguage ?? 'en-US,en;q=0.9'),
          systemTag: String(next.systemTag ?? globalThis.__wisp_locale.systemTag ?? 'en-US'),
          isRtl: Boolean(next.isRtl ?? globalThis.__wisp_locale.isRtl),
        };
        const snapshot = Object.assign({}, globalThis.__wisp_locale);
        for (const fn of globalThis.__wisp_locale_listeners.slice()) {
          try { fn(snapshot); } catch (e) { console.error('locale listener error: ' + e); }
        }
      };
      wisp.locale = {
        get tag() { return globalThis.__wisp_locale.tag; },
        get language() { return globalThis.__wisp_locale.language; },
        get region() { return globalThis.__wisp_locale.region; },
        get market() { return globalThis.__wisp_locale.market; },
        get timezone() { return globalThis.__wisp_locale.timezone; },
        get acceptLanguage() { return globalThis.__wisp_locale.acceptLanguage; },
        get systemTag() { return globalThis.__wisp_locale.systemTag; },
        get isRtl() { return Boolean(globalThis.__wisp_locale.isRtl); },
        get: function() { return Object.assign({}, globalThis.__wisp_locale); },
        onChange: function(listener) {
          if (typeof listener !== 'function') return function() {};
          globalThis.__wisp_locale_listeners.push(listener);
          return function() {
            const idx = globalThis.__wisp_locale_listeners.indexOf(listener);
            if (idx >= 0) globalThis.__wisp_locale_listeners.splice(idx, 1);
          };
        }
      };
    })();
    `,
    'wisp-bridge-wrapper.js',
  ).dispose();

  // Evaluate cartridge bundle inside isolated QuickJS context
  unwrapEval(options.code, options.filename ?? 'index.js').dispose();

  // Inspect module.exports keys
  const keysHandle = unwrapEval(
    `(function() {
      const exp = (module && module.exports) ? module.exports : exports;
      if (!exp || (typeof exp !== 'object' && typeof exp !== 'function')) return [];
      return Object.keys(exp);
    })()`,
    'inspect-exports.js',
  );
  const exportedKeys = (ctx.dump(keysHandle) as string[]) ?? [];
  keysHandle.dispose();

  let disposed = false;

  async function invoke(endpoint: string, args: unknown[] = []): Promise<unknown> {
    if (disposed) throw new Error('Sandbox has been disposed');
    const argsJson = JSON.stringify(args);
    const endpointJson = JSON.stringify(endpoint);
    const callPromiseHandle = unwrapEval(
      `(function() {
        const exp = (module && module.exports) ? module.exports : exports;
        const fn = exp && exp[${endpointJson}];
        if (typeof fn !== 'function') {
          throw new Error('Endpoint ' + ${endpointJson} + ' is not exported as a function');
        }
        return Promise.resolve(fn.apply(exp, ${argsJson}));
      })()`,
      `invoke-${endpoint}.js`,
    );

    const start = Date.now();
    return await new Promise<unknown>((resolve, reject) => {
      let finished = false;
      let pumpInterval: ReturnType<typeof setInterval> | undefined;
      const doneToken = `__wisp_result_${Math.random().toString(36).slice(2)}`;
      const errToken = `__wisp_error_${Math.random().toString(36).slice(2)}`;

      const cleanupTimer = () => {
        if (pumpInterval !== undefined) {
          clearInterval(pumpInterval);
          pumpInterval = undefined;
        }
      };

      const onSettle = ctx.newFunction('__settle', (okHandle, payloadHandle) => {
        if (finished) return;
        finished = true;
        cleanupTimer();
        const ok = Boolean(ctx.dump(okHandle));
        const dumped = ctx.dump(payloadHandle);
        if (ok) {
          resolve(dumped);
        } else {
          const msg =
            dumped && typeof dumped === 'object' && 'message' in dumped
              ? String((dumped as any).message)
              : String(dumped);
          reject(new Error(msg));
        }
      });
      ctx.setProp(ctx.global, doneToken, onSettle);
      onSettle.dispose();

      ctx.setProp(ctx.global, errToken, callPromiseHandle);
      callPromiseHandle.dispose();
      unwrapEval(
        `(function() {
          const p = globalThis[${JSON.stringify(errToken)}];
          delete globalThis[${JSON.stringify(errToken)}];
          p.then(
            (v) => { const cb = globalThis[${JSON.stringify(doneToken)}]; delete globalThis[${JSON.stringify(doneToken)}]; cb(true, v); },
            (e) => { const cb = globalThis[${JSON.stringify(doneToken)}]; delete globalThis[${JSON.stringify(doneToken)}]; cb(false, e && e.message ? { message: String(e.message) } : String(e)); }
          );
        })()`,
        `wire-${endpoint}.js`,
      ).dispose();

      if (!finished) {
        pumpInterval = setInterval(() => {
          if (finished) {
            cleanupTimer();
            return;
          }
          try {
            flushJobs();
          } catch (err) {
            finished = true;
            cleanupTimer();
            reject(err);
            return;
          }
          if (Date.now() - start > timeoutMs) {
            finished = true;
            cleanupTimer();
            reject(new Error(`QuickJS execution timed out after ${timeoutMs}ms for endpoint "${endpoint}"`));
          }
        }, 10);
      }
    });
  }

  function emitWsEvent(wsId: number, event: Record<string, unknown>) {
    if (disposed) return;
    const json = JSON.stringify(event);
    unwrapEval(
      `globalThis.__wisp_dispatch_ws_event(${Number(wsId)}, ${json});`,
      'ws-event.js',
    ).dispose();
  }

  function setLocale(next: MockLocaleInfo) {
    if (disposed) return;
    const json = JSON.stringify(next);
    unwrapEval(
      `globalThis.__wisp_set_locale(${json});`,
      'set-locale.js',
    ).dispose();
  }

  return {
    exportedKeys,
    invoke,
    emitWsEvent,
    setLocale,
    dispose() {
      if (disposed) return;
      disposed = true;
      for (const timer of activeTimers) clearTimeout(timer);
      activeTimers.clear();
      for (const entry of pendingTimerCallbacks.values()) {
        entry.fn.dispose();
      }
      pendingTimerCallbacks.clear();
      ctx.dispose();
      runtime.dispose();
    },
  };
}
