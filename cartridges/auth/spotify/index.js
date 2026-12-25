// Spotify Auth Cartridge for wisp
// Uses Spotify's Desktop OAuth 2.0 Device Authorization Flow (RFC 8628) so one
// unified Desktop token powers PlayPlay v5 audio (Ogg & FLAC), Color Lyrics,
// and Pathfinder metadata across all platforms without sp_dc or TOTP scraping.

const DESKTOP_CLIENT_ID = '65b708073fc0480ea92a077233ca87bd';
const DESKTOP_VERSION = '1.3.14.3042';
const DESKTOP_USER_AGENT = 'Spotify/1.3.14.3042';
const DEVICE_AUTHORIZE_URL = 'https://accounts.spotify.com/oauth2/device/authorize';
const TOKEN_URL = 'https://accounts.spotify.com/api/token';
const DEFAULT_SCOPES = 'streaming playlist-read-private playlist-modify-private playlist-modify-public ugc-image-upload user-read-private user-read-email user-library-read user-follow-read user-follow-modify user-read-playback-state user-modify-playback-state app-remote-control';

function _pbVarint(buf, value) {
  let v = Math.floor(Number(value));
  if (v < 0) v = 0;
  while (v >= 0x80) {
    buf.push((v % 0x80) | 0x80);
    v = Math.floor(v / 0x80);
  }
  buf.push(v & 0x7f);
}

function _pbFieldVarint(buf, num, value) {
  _pbVarint(buf, (num << 3) | 0);
  _pbVarint(buf, value);
}

function _pbFieldBytes(buf, num, bytes) {
  _pbVarint(buf, (num << 3) | 2);
  _pbVarint(buf, bytes.length);
  for (let i = 0; i < bytes.length; i++) buf.push(bytes[i]);
}

function _pbFieldString(buf, num, str) {
  const bytes = [];
  for (let i = 0; i < str.length; i++) {
    const c = str.charCodeAt(i);
    if (c < 0x80) bytes.push(c);
    else if (c < 0x800) bytes.push(0xc0 | (c >> 6), 0x80 | (c & 0x3f));
    else bytes.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
  }
  _pbFieldBytes(buf, num, bytes);
}

function _pbParseFields(bytes) {
  const out = [];
  let pos = 0;
  function readVarint() {
    let result = 0;
    let mul = 1;
    while (pos < bytes.length) {
      const b = bytes[pos++];
      result += (b & 0x7f) * mul;
      if ((b & 0x80) === 0) break;
      mul *= 128;
    }
    return result;
  }
  while (pos < bytes.length) {
    const key = readVarint();
    const num = Math.floor(key / 8);
    const wire = key % 8;
    if (wire === 0) {
      out.push({ num: num, wire: wire, varint: readVarint() });
    } else if (wire === 1) {
      out.push({ num: num, wire: wire, bytes: bytes.subarray(pos, pos + 8) });
      pos += 8;
    } else if (wire === 2) {
      const len = readVarint();
      if (pos + len > bytes.length) break;
      out.push({ num: num, wire: wire, bytes: bytes.subarray(pos, pos + len) });
      pos += len;
    } else if (wire === 5) {
      out.push({ num: num, wire: wire, bytes: bytes.subarray(pos, pos + 4) });
      pos += 4;
    } else {
      break;
    }
  }
  return out;
}

function _pbFirstBytes(fields, num) {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].num === num && fields[i].wire === 2) return fields[i].bytes;
  }
  return null;
}

function _bytesToAscii(bytes) {
  let out = '';
  for (let i = 0; i < bytes.length; i++) out += String.fromCharCode(bytes[i]);
  return out;
}

function _headerIgnoreCase(headers, name) {
  if (!headers || typeof headers !== 'object') return '';
  const target = String(name || '').toLowerCase();
  const keys = Object.keys(headers);
  for (let i = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === target) {
      return String(headers[keys[i]] || '');
    }
  }
  return '';
}

class SpotifyAuthCartridge {
  constructor(serviceId = 'spotify') {
    this.serviceId = serviceId;
  }

  async getSession() {
    if (!wisp.service || typeof wisp.service.getSession !== 'function') {
      return null;
    }
    return await wisp.service.getSession(this.serviceId);
  }

  async isAuthenticated() {
    const session = await this.getSession();
    if (!session) return false;
    if (session.refreshToken) return true;
    return !!(session.authMode === 'device_oauth' && session.accessToken && Date.now() < (session.expiresAtMs || 0));
  }

  async getAccessToken() {
    const tokens = await this.getTokens();
    return tokens ? tokens.accessToken : null;
  }

  async _fetchDesktopClientToken(accessToken) {
    try {
      const deviceId = (wisp.crypto && typeof wisp.crypto.randomHex === 'function')
        ? await wisp.crypto.randomHex(32)
        : '0123456789abcdef0123456789abcdef';
      const win = [];
      _pbFieldVarint(win, 1, 10);
      _pbFieldVarint(win, 3, 22631);
      _pbFieldVarint(win, 4, 2);
      _pbFieldVarint(win, 6, 9);
      _pbFieldVarint(win, 7, 34404);
      _pbFieldVarint(win, 8, 34404);
      _pbFieldVarint(win, 10, 1);
      const inner = [];
      _pbFieldBytes(inner, 4, win);
      const conn = [];
      _pbFieldBytes(conn, 1, inner);
      _pbFieldString(conn, 2, deviceId);
      const clientData = [];
      _pbFieldString(clientData, 1, DESKTOP_VERSION);
      _pbFieldString(clientData, 2, DESKTOP_CLIENT_ID);
      _pbFieldBytes(clientData, 3, conn);
      const ctReq = [];
      _pbFieldVarint(ctReq, 1, 1);
      _pbFieldBytes(ctReq, 2, clientData);

      const res = await wisp.fetch('https://clienttoken.spotify.com/v1/clienttoken', {
        method: 'POST',
        headers: {
          'Authorization': 'Bearer ' + accessToken,
          'Content-Type': 'application/x-protobuf',
          'Accept': 'application/x-protobuf',
          'User-Agent': DESKTOP_USER_AGENT
        },
        body: new Uint8Array(ctReq),
        responseType: 'bytes'
      });
      if (res.status === 200 && typeof res.bytes === 'function') {
        const respBytes = await res.bytes();
        const granted = _pbFirstBytes(_pbParseFields(respBytes), 2);
        if (granted) {
          const tokBytes = _pbFirstBytes(_pbParseFields(granted), 1);
          if (tokBytes) return _bytesToAscii(tokBytes);
        }
      }
    } catch (e) {
      console.warn('[Spotify/Auth] Desktop protobuf client token warning: ' + e);
    }
    return '';
  }

  async _fetchAccountProduct(accessToken, clientToken) {
    try {
      const url = 'https://api-partner.spotify.com/pathfinder/v2/query';
      const headers = {
        'Authorization': 'Bearer ' + accessToken,
        'Client-Token': clientToken || '',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'User-Agent': DESKTOP_USER_AGENT,
        'App-Platform': 'Win32',
        'Spotify-App-Version': DESKTOP_VERSION
      };
      const payload = {
        operationName: 'accountAttributes',
        variables: {},
        extensions: {
          persistedQuery: {
            version: 1,
            sha256Hash: '41cb03e50f4db7f661057895c23cbec5248dcc5dd3d5cde2ed4bc809ccc2d2e3'
          }
        }
      };
      const res = await wisp.fetch(url, {
        method: 'POST',
        headers: headers,
        body: JSON.stringify(payload)
      });
      if (res.status === 200) {
        const data = await res.json();
        const product = data && data.data && data.data.me && data.data.me.account && data.data.me.account.product;
        return product || 'FREE';
      }
    } catch (e) {
      console.warn('[Spotify/Auth] Failed to fetch account product attributes: ' + e);
    }
    return 'FREE';
  }

  async _buildAndSaveSession(accessToken, refreshToken, expiresInSecs, dpopInfo = null) {
    const desktopClientToken = await this._fetchDesktopClientToken(accessToken);
    const product = await this._fetchAccountProduct(accessToken, desktopClientToken);
    const isPremium = String(product).toUpperCase() === 'PREMIUM';
    const lifetimeMs = Math.max(60, Number(expiresInSecs || 3600)) * 1000;

    const newSession = {
      authMode: 'device_oauth',
      accessToken: accessToken,
      refreshToken: refreshToken || '',
      clientToken: desktopClientToken,
      desktopClientToken: desktopClientToken,
      expiresAtMs: Date.now() + lifetimeMs,
      clientId: DESKTOP_CLIENT_ID,
      product: product,
      isPremium: isPremium,
      tokenType: (dpopInfo && dpopInfo.tokenType) ? dpopInfo.tokenType : 'Bearer'
    };
    if (dpopInfo && dpopInfo.dpopPrivateKeyHex && dpopInfo.dpopPublicKey) {
      newSession.dpopPrivateKeyHex = dpopInfo.dpopPrivateKeyHex;
      newSession.dpopPublicKey = dpopInfo.dpopPublicKey;
      newSession.dpopNonce = dpopInfo.dpopNonce || '';
    }

    await wisp.service.setSession(this.serviceId, newSession);
    console.log('[Spotify/Auth] Desktop OAuth session saved (expires in: ' +
      Math.round(lifetimeMs / 1000) + 's, product: ' + product +
      ', isPremium: ' + isPremium +
      ', tokenType: ' + newSession.tokenType +
      ', dpop: ' + Boolean(newSession.dpopPrivateKeyHex) + ')');
    return newSession;
  }

  async getTokens(forceRefresh = false) {
    const session = await this.getSession();
    const now = Date.now();

    if (!forceRefresh &&
        session &&
        session.authMode === 'device_oauth' &&
        session.accessToken &&
        now < ((session.expiresAtMs || 0) - 60000)) {
      return session;
    }

    if (!wisp.service || typeof wisp.service.withRefreshLock !== 'function') {
      return null;
    }

    return await wisp.service.withRefreshLock(this.serviceId, async () => {
      const current = await this.getSession();
      if (!forceRefresh &&
          current &&
          current.authMode === 'device_oauth' &&
          current.accessToken &&
          Date.now() < ((current.expiresAtMs || 0) - 60000)) {
        return current;
      }

      const refreshToken = current && current.refreshToken;
      if (!refreshToken) {
        console.warn('[Spotify/Auth] NOT_AUTHENTICATED: OAuth refresh token missing. Please sign in to Spotify.');
        return null;
      }

      console.log('[Spotify/Auth] Refreshing Spotify Desktop OAuth token...');
      const body = 'grant_type=refresh_token' +
        '&refresh_token=' + encodeURIComponent(refreshToken) +
        '&client_id=' + encodeURIComponent(DESKTOP_CLIENT_ID);

      const useDpop = !!(current.dpopPrivateKeyHex &&
        current.dpopPublicKey &&
        wisp.crypto &&
        typeof wisp.crypto.createDpopProof === 'function');
      let dpopNonce = current.dpopNonce || '';

      const sendRefresh = async () => {
        const headers = {
          'Content-Type': 'application/x-www-form-urlencoded',
          'User-Agent': DESKTOP_USER_AGENT
        };
        if (useDpop) {
          headers['DPoP'] = await wisp.crypto.createDpopProof({
            privateKeyHex: current.dpopPrivateKeyHex,
            publicKey: current.dpopPublicKey,
            method: 'POST',
            url: TOKEN_URL,
            nonce: dpopNonce || null
          });
        }
        return await wisp.fetch(TOKEN_URL, {
          method: 'POST',
          headers: headers,
          body: body
        });
      };

      let res = await sendRefresh();
      let headerNonce = _headerIgnoreCase(res.headers, 'dpop-nonce');
      if (headerNonce) dpopNonce = headerNonce;

      let data = null;
      try {
        data = await res.json();
      } catch (_) {}

      for (let attempt = 0; attempt < 2; attempt++) {
        if (!useDpop ||
            (res.status !== 400 && res.status !== 401) ||
            !data ||
            data.error !== 'use_dpop_nonce' ||
            !dpopNonce) {
          break;
        }
        console.log('[Spotify/Auth] Retrying DPoP token refresh with server dpop-nonce (HTTP ' +
          res.status + ', attempt ' + (attempt + 1) + ')...');
        res = await sendRefresh();
        headerNonce = _headerIgnoreCase(res.headers, 'dpop-nonce');
        if (headerNonce) dpopNonce = headerNonce;
        try {
          data = await res.json();
        } catch (_) {
          data = null;
        }
      }

      if (res.status !== 200) {
        const errCode = (data && data.error) ? String(data.error) : 'unknown';
        const errDesc = (data && data.error_description) ? String(data.error_description) : '';
        console.error('[Spotify/Auth] OAuth token refresh failed: HTTP ' + res.status +
          ' (' + errCode + (errDesc ? ': ' + errDesc : '') + ')');
        return null;
      }

      if (!data || !data.access_token) {
        console.error('[Spotify/Auth] OAuth refresh response missing access_token');
        return null;
      }

      if (useDpop) {
        console.log('[Spotify/Auth] DPoP token refresh succeeded (tokenType=' +
          (data.token_type || 'Bearer') + ', hasNonce=' + Boolean(dpopNonce) + ')');
      }

      const nextRefresh = data.refresh_token || refreshToken;
      const dpopInfo = useDpop
        ? {
            dpopPrivateKeyHex: current.dpopPrivateKeyHex,
            dpopPublicKey: current.dpopPublicKey,
            dpopNonce: dpopNonce,
            tokenType: data.token_type || current.tokenType || 'Bearer'
          }
        : { tokenType: data.token_type || current.tokenType || 'Bearer' };
      return await this._buildAndSaveSession(
        data.access_token,
        nextRefresh,
        data.expires_in || 3600,
        dpopInfo
      );
    });
  }

  async isPremium() {
    const session = await this.getSession();
    if (!session) return false;
    if (session.isPremium !== undefined) return !!session.isPremium;
    if (session.refreshToken) {
      const tokens = await this.getTokens(false);
      return !!(tokens && tokens.isPremium);
    }
    return false;
  }

  async login() {
    if (!wisp.auth || typeof wisp.auth.openDeviceLogin !== 'function') {
      console.warn('[Spotify/Auth] wisp.auth.openDeviceLogin not available');
      return null;
    }

    const authRes = await wisp.fetch(DEVICE_AUTHORIZE_URL, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'User-Agent': DESKTOP_USER_AGENT
      },
      body: 'client_id=' + encodeURIComponent(DESKTOP_CLIENT_ID) +
        '&scope=' + encodeURIComponent(DEFAULT_SCOPES)
    });

    if (authRes.status !== 200) {
      console.error('[Spotify/Auth] Device authorization request failed: HTTP ' + authRes.status);
      return null;
    }

    const device = await authRes.json();
    if (!device || !device.device_code || !device.user_code) {
      console.error('[Spotify/Auth] Device authorization response missing required fields');
      return null;
    }

    let dpopKeyPair = null;
    if (wisp.crypto && typeof wisp.crypto.generateP256KeyPair === 'function') {
      try {
        dpopKeyPair = await wisp.crypto.generateP256KeyPair();
      } catch (e) {
        console.warn('[Spotify/Auth] Failed to generate DPoP keypair: ' + e);
      }
    }

    const dialogRes = await wisp.auth.openDeviceLogin({
      title: 'Log in to Spotify',
      userCode: String(device.user_code),
      verificationUri: String(device.verification_uri || 'https://spotify.com/pair'),
      verificationUriComplete: device.verification_uri_complete ? String(device.verification_uri_complete) : null,
      tokenUrl: TOKEN_URL,
      deviceCode: String(device.device_code),
      clientId: DESKTOP_CLIENT_ID,
      intervalSecs: Number(device.interval || 5),
      expiresInSecs: Number(device.expires_in || 300),
      userAgent: DESKTOP_USER_AGENT,
      dpopPrivateKeyHex: dpopKeyPair ? dpopKeyPair.privateKeyHex : null,
      dpopPublicKey: dpopKeyPair ? dpopKeyPair.publicKey : null
    });

    if (!dialogRes || dialogRes.cancelled || !dialogRes.result || !dialogRes.result.accessToken) {
      console.log('[Spotify/Auth] Device login cancelled or incomplete');
      return null;
    }

    const tok = dialogRes.result;
    console.log('[Spotify/Auth] Device login completed (tokenType=' +
      (tok.tokenType || 'Bearer') + ', dpopUsed=' + Boolean(tok.dpopUsed) +
      ', hasDpopNonce=' + Boolean(tok.dpopNonce) + ')');
    const dpopInfo = (tok.dpopUsed && dpopKeyPair)
      ? {
          dpopPrivateKeyHex: dpopKeyPair.privateKeyHex,
          dpopPublicKey: dpopKeyPair.publicKey,
          dpopNonce: tok.dpopNonce || '',
          tokenType: tok.tokenType || 'Bearer'
        }
      : { tokenType: tok.tokenType || 'Bearer' };
    return await this._buildAndSaveSession(
      tok.accessToken,
      tok.refreshToken || '',
      tok.expiresIn || 3600,
      dpopInfo
    );
  }

  async logout() {
    if (wisp.service && typeof wisp.service.clearSession === 'function') {
      await wisp.service.clearSession(this.serviceId);
    }
    console.log('[Spotify/Auth] Logged out and session cleared');
    return true;
  }
}

const authInstance = new SpotifyAuthCartridge('spotify');

const AuthExport = {
  login: () => authInstance.login(),
  logout: () => authInstance.logout(),
  getSession: () => authInstance.getSession(),
  isAuthenticated: () => authInstance.isAuthenticated(),
  isPremium: () => authInstance.isPremium(),
  getTokens: (forceRefresh) => authInstance.getTokens(forceRefresh)
};

if (typeof module !== 'undefined' && module.exports) {
  module.exports = AuthExport;
}
