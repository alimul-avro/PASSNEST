/**
 * PASSNEST Autofill — Background Service Worker / Script.
 *
 * Talks only to the local PASSNEST host (`com.passnest.autofill`). Makes no
 * network requests and stores no credentials. Every question to PASSNEST
 * carries the address that the browser knows for the page, never one that the
 * page claims.
 */

const api = chrome; // Firefox has it too
const NATIVE_HOST_NAME = 'com.passnest.autofill';
const KEEP_MS = 3 * 60 * 1000;

const DEFAULTS = { offerSave: true, passkeys: true, neverSave: [] };

function isSupportedWebUrl(url) {
  try {
    const { protocol } = new URL(url);
    return protocol === 'http:' || protocol === 'https:';
  } catch (_) {
    return false;
  }
}

/** Calls a browser function that may use a callback or a promise. */
function call(target, name, ...args) {
  return new Promise((resolve) => {
    try {
      target[name](...args, (answer) => {
        const error = api.runtime.lastError;
        resolve(error ? { __error: error.message || 'failed' } : answer);
      });
    } catch (error) {
      resolve({ __error: (error && error.message) || 'failed' });
    }
  });
}

async function ask(payload) {
  const answer = await call(api.runtime, 'sendNativeMessage', NATIVE_HOST_NAME, payload);
  if (answer && !answer.__error) return answer;
  return {
    ok: false,
    status: 'native_host_unavailable',
    message: (answer && answer.__error) || 'PASSNEST could not be reached.',
  };
}

async function settings() {
  const saved = await call(api.storage.local, 'get', DEFAULTS);
  return saved && !saved.__error ? saved : DEFAULTS;
}

async function activeTab() {
  const tabs = await call(api.tabs, 'query', { active: true, currentWindow: true });
  return Array.isArray(tabs) && tabs.length > 0 ? tabs[0] : null;
}

/** The address of the page or frame that asks. */
async function addressOf(sender) {
  if (sender && sender.tab) {
    return sender.frameId === 0 ? sender.tab.url || sender.url : sender.url;
  }
  const tab = await activeTab(); // the popup of the extension
  return tab ? tab.url : null;
}

const UNSUPPORTED = {
  ok: false,
  status: 'unsupported_page',
  message: 'PASSNEST works on http:// and https:// websites.',
};

// Logins that wait for the answer of the person, by tab. They are only kept
// in memory, and not for long.
const waiting = new Map();
const names = new Map();

function dropOld() {
  const limit = Date.now() - KEEP_MS;
  for (const map of [waiting, names]) {
    for (const [tab, item] of map) if (item.at < limit) map.delete(tab);
  }
}

async function noticeLogin(message, url, tabId) {
  dropOld();
  const host = new URL(url).hostname;
  let username = String(message.username || '');
  const password = String(message.password || '');
  if (!password) {
    if (username) names.set(tabId, { at: Date.now(), host, username });
    return;
  }
  // The user name came on an earlier page of the same website.
  const earlier = names.get(tabId);
  const site = (h) => h.split('.').slice(-2).join('.');
  if (!username && earlier && site(earlier.host) === site(host)) username = earlier.username;

  const item = { at: Date.now(), url, host, username, password, isChange: Boolean(message.isChange) };
  item.ready = (async () => {
    const chosen = await settings();
    if (!chosen.offerSave || chosen.neverSave.includes(host)) return false;
    const answer = await ask({ action: 'check_login', url, username, password });
    item.status = answer.status;
    item.recordId = answer.recordId;
    item.title = answer.title;
    return answer.status === 'locked' || answer.status === 'new' || answer.status === 'changed';
  })();
  waiting.set(tabId, item);
  if (!(await item.ready) && waiting.get(tabId) === item) waiting.delete(tabId);
}

async function confirmSave(tabId) {
  const item = waiting.get(tabId);
  if (!item) return { ok: false, message: 'This took too long. Please log in again.' };
  if (item.status === 'locked') {
    const answer = await ask({
      action: 'check_login', url: item.url, username: item.username, password: item.password,
    });
    if (!answer.ok) return answer;
    item.status = answer.status;
    item.recordId = answer.recordId;
    if (answer.status === 'known') {
      waiting.delete(tabId);
      return { ok: true };
    }
  }
  const answer = await ask({
    action: 'save_login',
    url: item.url,
    username: item.username,
    password: item.password,
    recordId: item.recordId || '',
  });
  if (answer.ok) waiting.delete(tabId);
  return answer;
}

/** Sends to the page itself, and not to frames of other websites in it. */
async function toPage(tab, message) {
  const answer = await call(api.tabs, 'sendMessage', tab.id, message, { frameId: 0 });
  return answer && !answer.__error
    ? answer
    : { ok: false, status: 'no_content_script', message: 'Reload the page and try again.' };
}

async function handle(message, sender) {
  if (!message || typeof message.type !== 'string') {
    return { ok: false, status: 'invalid_request' };
  }
  const tabId = sender && sender.tab ? sender.tab.id : null;
  const recordId = typeof message.recordId === 'string' ? message.recordId : '';

  switch (message.type) {
    case 'PASSNEST_PING':
      return ask({ action: 'ping' });
    case 'PASSNEST_FOCUS_APP':
      return ask({ action: 'focus_app' });
    case 'PASSNEST_LOCK':
      return tabId === null ? ask({ action: 'lock' }) : { ok: false };
    case 'PASSNEST_OPEN_SEARCH': {
      // The search is only in the popup, which pages can't read or control.
      if (!api.action || typeof api.action.openPopup !== 'function') return { ok: false };
      try {
        await api.action.openPopup();
        return { ok: true };
      } catch (_) {
        return { ok: false };
      }
    }
    case 'PASSNEST_SEARCH': {
      if (tabId !== null) return { ok: false };
      const tab = await activeTab();
      return ask({ action: 'search', text: String(message.text || ''), url: (tab && tab.url) || '' });
    }
    case 'PASSNEST_GENERATE':
      return ask({ action: 'generate_password' });
    case 'PASSNEST_PASSKEY_RESULT':
      return ask({ action: 'passkey_result', requestId: String(message.requestId) });
    case 'PASSNEST_PASSKEY_CANCEL':
      return ask({ action: 'passkey_cancel', requestId: String(message.requestId) });
    case 'PASSNEST_SETTINGS':
      if (tabId !== null) return { ok: false };
      if (message.change) await call(api.storage.local, 'set', message.change);
      return settings();
    case 'PASSNEST_DROP_SAVE': {
      const item = waiting.get(tabId);
      waiting.delete(tabId);
      if (item && message.never) {
        const { neverSave } = await settings();
        await call(api.storage.local, 'set', { neverSave: [...new Set([...neverSave, item.host])] });
      }
      return { ok: true };
    }
    case 'PASSNEST_CONFIRM_SAVE':
      return confirmSave(tabId);
    case 'PASSNEST_PENDING_SAVE': {
      dropOld();
      const item = waiting.get(tabId);
      if (!item || !(await item.ready)) return { ok: false };
      return {
        ok: true,
        status: item.status,
        title: item.title,
        host: item.host,
        username: item.username,
        isChange: item.isChange,
      };
    }
  }

  const url = await addressOf(sender);
  if (!isSupportedWebUrl(url)) return UNSUPPORTED;

  switch (message.type) {
    case 'PASSNEST_LIST_MATCHES':
      return ask({ action: 'list_matches', url });
    case 'PASSNEST_GET_CREDENTIAL':
      return ask({ action: 'get_credential', url, recordId });
    case 'PASSNEST_GET_CODE':
      return ask({ action: 'get_code', url, recordId });
    case 'PASSNEST_LOGIN_SENT':
      if (tabId !== null) await noticeLogin(message, url, tabId);
      return { ok: true };
    case 'PASSNEST_PASSKEY_START': {
      if (!(await settings()).passkeys) return { ok: false, status: 'off' };
      const action = message.kind === 'create' ? 'passkey_create' : 'passkey_get';
      return ask({ action, url, options: message.options });
    }
    case 'PASSNEST_FILL_ACTIVE_TAB': {
      const tab = await activeTab();
      if (tabId !== null || !tab) return UNSUPPORTED;
      const answer = await ask({
        action: 'get_credential', url: tab.url, recordId, confirmed: message.confirmed === true,
      });
      if (!answer.ok || !answer.credential) return answer;
      return toPage(tab, {
        type: 'PASSNEST_APPLY_FILL',
        credential: answer.credential,
        manual: Boolean(message.manual),
      });
    }
    case 'PASSNEST_FILL_CODE_ACTIVE_TAB': {
      const tab = await activeTab();
      if (tabId !== null || !tab) return UNSUPPORTED;
      const answer = await ask({ action: 'get_code', url: tab.url, recordId });
      return answer.ok ? toPage(tab, { type: 'PASSNEST_APPLY_CODE', code: answer.code }) : answer;
    }
    case 'PASSNEST_COMMAND_ACTIVE_TAB': {
      const tab = await activeTab();
      if (tabId !== null || !tab) return UNSUPPORTED;
      return toPage(tab, { type: 'PASSNEST_COMMAND', command: message.command });
    }
    default:
      return { ok: false, status: 'unknown_message' };
  }
}

api.runtime.onMessage.addListener((message, sender, sendResponse) => {
  handle(message, sender).then(sendResponse, () => sendResponse({ ok: false, status: 'error' }));
  return true;
});

api.commands.onCommand.addListener(async (command) => {
  const tab = await activeTab();
  if (tab && isSupportedWebUrl(tab.url)) toPage(tab, { type: 'PASSNEST_COMMAND', command });
});

api.tabs.onRemoved.addListener((tabId) => {
  waiting.delete(tabId);
  names.delete(tabId);
});
