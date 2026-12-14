/**
 * PASSNEST Autofill — Background Service Worker / Script.
 *
 * Communicates strictly with the local PASSNEST Native Messaging host
 * (`com.passnest.autofill`). Makes zero network requests, persists zero
 * credentials, and binds every credential query to the browser-verified tab URL.
 */

const api = typeof browser !== 'undefined' ? browser : chrome;
const NATIVE_HOST_NAME = 'com.passnest.autofill';

function isSupportedWebUrl(url) {
  if (!url || typeof url !== 'string') return false;
  try {
    const parsed = new URL(url);
    return parsed.protocol === 'http:' || parsed.protocol === 'https:';
  } catch (_) {
    return false;
  }
}

function sendNativeRequest(payload) {
  return new Promise((resolve) => {
    try {
      const maybePromise = api.runtime.sendNativeMessage(
        NATIVE_HOST_NAME,
        payload,
        (response) => {
          const err = api.runtime.lastError;
          if (err) {
            resolve({
              ok: false,
              status: 'native_host_unavailable',
              message:
                err.message ||
                'Native Messaging host is not registered or PASSNEST is not running.',
            });
            return;
          }
          resolve(
            response || {
              ok: false,
              status: 'empty_response',
              message: 'No response from PASSNEST.',
            }
          );
        }
      );
      // Firefox returns a Promise from browser.runtime.sendNativeMessage
      if (maybePromise && typeof maybePromise.then === 'function') {
        maybePromise
          .then((res) => resolve(res || { ok: false, status: 'empty_response' }))
          .catch((err) =>
            resolve({
              ok: false,
              status: 'native_host_unavailable',
              message:
                (err && err.message) ||
                'Native Messaging host is not registered or PASSNEST is not running.',
            })
          );
      }
    } catch (err) {
      resolve({
        ok: false,
        status: 'native_host_unavailable',
        message:
          (err && err.message) ||
          'Could not connect to PASSNEST Native Messaging host.',
      });
    }
  });
}

async function getActiveTab() {
  const tabs = await new Promise((resolve) => {
    try {
      const p = api.tabs.query({ active: true, currentWindow: true }, (res) =>
        resolve(res || [])
      );
      if (p && typeof p.then === 'function') {
        p.then(resolve).catch(() => resolve([]));
      }
    } catch (_) {
      resolve([]);
    }
  });
  return tabs && tabs.length > 0 ? tabs[0] : null;
}

async function handleExtensionMessage(message, sender) {
  if (!message || typeof message.type !== 'string') {
    return { ok: false, status: 'invalid_request' };
  }

  switch (message.type) {
    case 'PASSNEST_PING': {
      return await sendNativeRequest({ action: 'ping' });
    }

    case 'PASSNEST_FOCUS_APP': {
      return await sendNativeRequest({ action: 'focus_app' });
    }

    case 'PASSNEST_LIST_MATCHES': {
      // Always prefer browser-verified sender.tab.url over content-script strings.
      let targetUrl = sender && sender.tab && sender.tab.url ? sender.tab.url : null;
      if (!targetUrl) {
        const tab = await getActiveTab();
        targetUrl = tab ? tab.url : null;
      }
      if (!isSupportedWebUrl(targetUrl)) {
        return {
          ok: false,
          status: 'unsupported_page',
          message: 'Autofill is only available on http:// and https:// websites.',
        };
      }
      return await sendNativeRequest({
        action: 'list_matches',
        url: targetUrl,
      });
    }

    case 'PASSNEST_GET_CREDENTIAL': {
      const recordId = typeof message.recordId === 'string' ? message.recordId : '';
      if (!recordId) {
        return { ok: false, status: 'invalid_request', message: 'Missing record ID.' };
      }
      let targetUrl = sender && sender.tab && sender.tab.url ? sender.tab.url : null;
      if (!targetUrl) {
        const tab = await getActiveTab();
        targetUrl = tab ? tab.url : null;
      }
      if (!isSupportedWebUrl(targetUrl)) {
        return { ok: false, status: 'unsupported_page' };
      }
      return await sendNativeRequest({
        action: 'get_credential',
        url: targetUrl,
        recordId,
      });
    }

    case 'PASSNEST_FILL_ACTIVE_TAB': {
      const recordId = typeof message.recordId === 'string' ? message.recordId : '';
      const tab = await getActiveTab();
      if (!tab || !tab.id || !isSupportedWebUrl(tab.url)) {
        return {
          ok: false,
          status: 'unsupported_page',
          message: 'Open a website login page before autofilling.',
        };
      }
      const credResp = await sendNativeRequest({
        action: 'get_credential',
        url: tab.url,
        recordId,
      });
      if (!credResp || !credResp.ok || !credResp.credential) {
        return credResp || { ok: false, status: 'error' };
      }
      return await new Promise((resolve) => {
        try {
          const p = api.tabs.sendMessage(
            tab.id,
            {
              type: 'PASSNEST_APPLY_FILL',
              credential: credResp.credential,
              manual: Boolean(message.manual),
            },
            (res) => {
              const err = api.runtime.lastError;
              if (err) {
                resolve({
                  ok: false,
                  status: 'no_content_script',
                  message: 'Reload the page and try again.',
                });
                return;
              }
              resolve(res || { ok: false, status: 'no_fields' });
            }
          );
          if (p && typeof p.then === 'function') {
            p.then((res) => resolve(res || { ok: false, status: 'no_fields' })).catch(() =>
              resolve({
                ok: false,
                status: 'no_content_script',
                message: 'Reload the page and try again.',
              })
            );
          }
        } catch (_) {
          resolve({ ok: false, status: 'no_content_script' });
        }
      });
    }

    default:
      return { ok: false, status: 'unknown_message' };
  }
}

api.runtime.onMessage.addListener((message, sender, sendResponse) => {
  handleExtensionMessage(message, sender).then(sendResponse);
  return true;
});
