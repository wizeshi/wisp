// Deezer Auth Cartridge for wisp
// Manages ARL cookie capture (webview with manual fallback on failure) and gw-light.php
// token refresh for Deezer-dependent audio cartridges.

const USER_AGENT = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36';
const GW_LIGHT_URL = 'https://www.deezer.com/ajax/gw-light.php';
const TOKEN_TTL_MS = 45 * 60 * 1000;

function getHeaderInsensitive(headers, name) {
  if (!headers || typeof headers !== 'object') return null;
  const target = name.toLowerCase();
  const keys = Object.keys(headers);
  for (let i = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === target) {
      return headers[keys[i]];
    }
  }
  return null;
}

function extractSidCookie(headers) {
  const raw = getHeaderInsensitive(headers, 'set-cookie');
  if (!raw) return null;
  const text = Array.isArray(raw) ? raw.join('; ') : String(raw);
  const match = text.match(/\bsid=([^;,\s]+)/i);
  return match ? match[1] : null;
}

class DeezerAuthCartridge {
  constructor(serviceId = 'deezer') {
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
    return !!(session && session.cookies && session.cookies.arl);
  }

  async isPremium() {
    const session = await this.getSession();
    if (!session || !(session.cookies && session.cookies.arl)) return false;
    if (session.isPremium !== undefined) return Boolean(session.isPremium);
    const tokens = await this.getTokens(false);
    return Boolean(tokens && tokens.isPremium);
  }

  async _fetchUserData(arl) {
    const cleanArl = String(arl || '').trim();
    if (!cleanArl) {
      throw new Error('EMPTY_ARL: Deezer ARL token is required');
    }

    const url = GW_LIGHT_URL + '?method=deezer.getUserData&input=3&api_version=1.0&api_token=null';
    const res = await wisp.fetch(url, {
      method: 'POST',
      headers: {
        'Cookie': 'arl=' + cleanArl,
        'User-Agent': USER_AGENT,
        'Accept': 'application/json',
        'Content-Type': 'application/json',
        'Origin': 'https://www.deezer.com',
        'Referer': 'https://www.deezer.com/',
        'Accept-Language': (typeof wisp !== 'undefined' && wisp && wisp.locale && wisp.locale.acceptLanguage) || 'en-US,en;q=0.9'
      },
      body: '{}'
    });

    if (res.status !== 200) {
      throw new Error('Deezer gateway returned HTTP ' + res.status);
    }

    const data = await res.json();
    const results = data && data.results;
    const user = results && results.USER;
    const userId = user && Number(user.USER_ID);
    if (!user || !userId || userId <= 0) {
      throw new Error('INVALID_ARL: Deezer ARL cookie is invalid or expired');
    }

    const sid = extractSidCookie(res.headers);
    const opts = user.OPTIONS || {};
    const apiToken = results.checkForm || '';
    const licenseToken = opts.license_token || '';
    const canStreamHq = Boolean(opts.web_hq || opts.mobile_hq);
    const canStreamLossless = Boolean(opts.web_lossless || opts.mobile_lossless);
    const isPremium = canStreamHq || canStreamLossless;

    return {
      cookies: sid ? { arl: cleanArl, sid: sid } : { arl: cleanArl },
      apiToken: apiToken,
      licenseToken: licenseToken,
      userId: String(userId),
      username: user.BLOG_NAME || '',
      isPremium: isPremium,
      canStreamHq: canStreamHq,
      canStreamLossless: canStreamLossless,
      expiresAtMs: Date.now() + TOKEN_TTL_MS
    };
  }

  async getTokens(forceRefresh = false) {
    const session = await this.getSession();
    const now = Date.now();

    if (
      !forceRefresh &&
      session &&
      session.cookies &&
      session.cookies.arl &&
      session.apiToken &&
      session.licenseToken &&
      session.expiresAtMs &&
      now < (session.expiresAtMs - 60000)
    ) {
      return session;
    }

    if (!wisp.service || typeof wisp.service.withRefreshLock !== 'function') {
      return session;
    }

    return await wisp.service.withRefreshLock(this.serviceId, async () => {
      const current = await this.getSession();
      if (
        !forceRefresh &&
        current &&
        current.cookies &&
        current.cookies.arl &&
        current.apiToken &&
        current.licenseToken &&
        current.expiresAtMs &&
        Date.now() < (current.expiresAtMs - 60000)
      ) {
        return current;
      }

      const arl = current && current.cookies && current.cookies.arl;
      if (!arl) {
        console.warn('[Deezer/Auth] NOT_AUTHENTICATED: arl cookie missing in vault.');
        return null;
      }

      const refreshed = await this._fetchUserData(arl);
      await wisp.service.setSession(this.serviceId, refreshed);
      console.log(
        '[Deezer/Auth] Session refreshed (userId=' +
          refreshed.userId +
          ', isPremium=' +
          refreshed.isPremium +
          ', lossless=' +
          refreshed.canStreamLossless +
          ')'
      );
      return refreshed;
    });
  }

  async login() {
    let arl = null;
    let webviewFailed = false;

    if (wisp.auth && typeof wisp.auth.openLogin === 'function') {
      try {
        const res = await wisp.auth.openLogin({
          url: 'https://www.deezer.com/login',
          title: 'Log in to Deezer',
          targetCookies: ['arl'],
          cookieUrls: ['https://www.deezer.com', 'https://deezer.com']
        });

        if (res && res.error) {
          console.warn('[Deezer/Auth] WebView login failed: ' + res.error);
          webviewFailed = true;
        } else if (res && res.cookies && res.cookies.arl) {
          arl = String(res.cookies.arl).trim();
        } else {
          // User closed the WebView manually without completing login.
          return null;
        }
      } catch (err) {
        console.warn('[Deezer/Auth] WebView login threw: ' + err);
        webviewFailed = true;
      }
    } else {
      webviewFailed = true;
    }

    // Only prompt for manual ARL input when the embedded WebView itself failed/is unavailable.
    if (webviewFailed) {
      if (!wisp.auth || typeof wisp.auth.promptInput !== 'function') {
        throw new Error('Neither webview login nor manual ARL prompt is available');
      }
      const current = await this.getSession();
      const inputRes = await wisp.auth.promptInput({
        title: 'Deezer ARL Cookie',
        description: 'Embedded login is unavailable. Paste your Deezer arl cookie value from your browser.',
        label: 'ARL Cookie',
        hint: '192-character hex string',
        defaultValue: (current && current.cookies && current.cookies.arl) || '',
        link: 'https://www.deezer.com',
        linkText: 'Open Deezer',
        isSecret: true
      });

      if (!inputRes || !inputRes.value || !String(inputRes.value).trim()) {
        return null;
      }
      arl = String(inputRes.value).trim();
    }

    const session = await this._fetchUserData(arl);
    await wisp.service.setSession(this.serviceId, session);
    console.log('[Deezer/Auth] Logged in as userId=' + session.userId + ' (isPremium=' + session.isPremium + ')');
    return session;
  }

  async logout() {
    if (wisp.service && typeof wisp.service.clearSession === 'function') {
      await wisp.service.clearSession(this.serviceId);
    }
    console.log('[Deezer/Auth] Logged out and session cleared');
    return true;
  }
}

const authInstance = new DeezerAuthCartridge('deezer');

module.exports = {
  login: () => authInstance.login(),
  logout: () => authInstance.logout(),
  getSession: () => authInstance.getSession(),
  isAuthenticated: () => authInstance.isAuthenticated(),
  isPremium: () => authInstance.isPremium(),
  getTokens: (forceRefresh) => authInstance.getTokens(forceRefresh)
};
