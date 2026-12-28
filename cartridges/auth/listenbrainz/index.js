// ListenBrainz Auth Cartridge for wisp
// Manages user tokens via native promptInput dialog and wisp.service vault.

const VALIDATE_TOKEN_URL = 'https://api.listenbrainz.org/1/validate-token';

class ListenBrainzAuthCartridge {
  constructor(serviceId = 'listenbrainz') {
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
    return Boolean(session && (session.userToken || session.accessToken));
  }

  async getTokens() {
    const session = await this.getSession();
    if (session && (session.userToken || session.accessToken)) {
      const token = session.userToken || session.accessToken;
      return {
        accessToken: token,
        userToken: token,
        userName: session.userName || ''
      };
    }
    return null;
  }

  async login() {
    if (!wisp.auth || typeof wisp.auth.promptInput !== 'function') {
      console.warn('[ListenBrainz/Auth] wisp.auth.promptInput not available');
      return null;
    }

    const current = await this.getSession();
    const res = await wisp.auth.promptInput({
      title: 'ListenBrainz User Token',
      description: 'Enter your ListenBrainz user token to submit listens.',
      label: 'User Token',
      hint: 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx',
      defaultValue: (current && (current.userToken || current.accessToken)) || '',
      link: 'https://listenbrainz.org/settings/',
      linkText: 'Get Token',
      isSecret: true
    });

    if (!res || res.cancelled || !res.value || !res.value.trim()) {
      return null;
    }

    const userToken = res.value.trim();
    let userName = '';

    try {
      const check = await wisp.fetch(VALIDATE_TOKEN_URL, {
        method: 'GET',
        headers: {
          Authorization: 'Token ' + userToken,
          Accept: 'application/json'
        },
        label: 'ListenBrainz Validate Token'
      });
      if (check && check.status >= 200 && check.status < 300) {
        const data = await check.json();
        if (data && data.valid === false) {
          console.warn('[ListenBrainz/Auth] Token rejected by ListenBrainz');
          return null;
        }
        if (data && data.user_name) {
          userName = String(data.user_name);
        }
      }
    } catch (e) {
      console.warn('[ListenBrainz/Auth] Token validation request failed: ' + e);
    }

    const session = {
      accessToken: userToken,
      userToken: userToken,
      userName: userName
    };
    await wisp.service.setSession(this.serviceId, session);
    console.log('[ListenBrainz/Auth] User token saved to session vault');
    return session;
  }

  async logout() {
    if (wisp.service && typeof wisp.service.clearSession === 'function') {
      await wisp.service.clearSession(this.serviceId);
    }
    console.log('[ListenBrainz/Auth] Session cleared');
    return true;
  }
}

const authInstance = new ListenBrainzAuthCartridge('listenbrainz');

if (typeof module !== 'undefined' && module.exports) {
  module.exports = {
    login: () => authInstance.login(),
    logout: () => authInstance.logout(),
    getSession: () => authInstance.getSession(),
    isAuthenticated: () => authInstance.isAuthenticated(),
    getTokens: () => authInstance.getTokens()
  };
}
