/**
 * PASSNEST Autofill — Content Script.
 *
 * Detects login forms, username/email inputs, password inputs, and multi-step
 * login flows. Shows a lightweight shadow-DOM suggestion popover when the user
 * focuses a login field, displays the verified domain and account being filled,
 * and fills inputs safely without logging any credentials.
 */

(function () {
  if (window.__passnestAutofillLoaded) return;
  window.__passnestAutofillLoaded = true;

  const api = typeof browser !== 'undefined' ? browser : chrome;

  const IGNORED_RE = /\b(search|query|find|filter|otp|totp|captcha|promo|coupon|card|cvv|cvc|zip|postal)\b/i;
  const USER_RE = /\b(user|username|login|account|identifier|signin|sign[_-]?in|handle|member)\b/i;
  const EMAIL_RE = /\b(email|e-mail|mail)\b/i;

  let activeInput = null;
  let popoverHost = null;
  let lastFocusedLoginField = null;

  function isVisible(el) {
    if (!el || !el.isConnected) return false;
    if (el.disabled || el.readOnly) return false;
    const style = window.getComputedStyle(el);
    if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') {
      return false;
    }
    const rect = el.getBoundingClientRect();
    return rect.width >= 20 && rect.height >= 12;
  }

  function fieldSignals(input) {
    return [
      input.name || '',
      input.id || '',
      input.placeholder || '',
      input.getAttribute('aria-label') || '',
      input.getAttribute('autocomplete') || '',
    ].join(' ');
  }

  function isPasswordInput(input) {
    if (!input || input.tagName !== 'INPUT') return false;
    const type = (input.type || '').toLowerCase();
    const ac = (input.getAttribute('autocomplete') || '').toLowerCase();
    return type === 'password' || ac === 'current-password' || ac === 'new-password';
  }

  function isEmailInput(input) {
    if (!input || input.tagName !== 'INPUT') return false;
    const type = (input.type || '').toLowerCase();
    const ac = (input.getAttribute('autocomplete') || '').toLowerCase();
    const sig = fieldSignals(input);
    if (IGNORED_RE.test(sig)) return false;
    return type === 'email' || ac === 'email' || EMAIL_RE.test(sig);
  }

  function isUsernameInput(input) {
    if (!input || input.tagName !== 'INPUT') return false;
    const type = (input.type || 'text').toLowerCase();
    if (!['text', 'email', 'tel', ''].includes(type)) return false;
    const ac = (input.getAttribute('autocomplete') || '').toLowerCase();
    const sig = fieldSignals(input);
    if (IGNORED_RE.test(sig)) return false;
    if (ac === 'username' || ac === 'email' || type === 'email') return true;
    return USER_RE.test(sig) || EMAIL_RE.test(sig);
  }

  function findLoginFields(contextInput) {
    const scope = (contextInput && contextInput.form) || document;
    const allInputs = Array.from(scope.querySelectorAll('input')).filter(isVisible);

    const passwordFields = allInputs.filter(isPasswordInput);
    const emailFields = allInputs.filter((i) => !isPasswordInput(i) && isEmailInput(i));
    const usernameFields = allInputs.filter(
      (i) => !isPasswordInput(i) && !isEmailInput(i) && isUsernameInput(i)
    );

    // If a password field exists and no explicitly named username field was found,
    // pick the closest preceding visible text input in the same form/document.
    if (passwordFields.length > 0 && usernameFields.length === 0 && emailFields.length === 0) {
      const pw = passwordFields[0];
      const idx = allInputs.indexOf(pw);
      for (let i = idx - 1; i >= 0; i--) {
        const candidate = allInputs[i];
        const t = (candidate.type || 'text').toLowerCase();
        if (['text', 'email', 'tel', ''].includes(t) && !IGNORED_RE.test(fieldSignals(candidate))) {
          usernameFields.push(candidate);
          break;
        }
      }
    }

    return {
      usernameFields,
      emailFields,
      passwordFields,
    };
  }

  function isCandidateLoginInput(el) {
    if (!el || el.tagName !== 'INPUT' || !isVisible(el)) return false;
    if (isPasswordInput(el)) return true;
    if (isUsernameInput(el) || isEmailInput(el)) return true;
    // If inside a form that contains a password input, treat text inputs above it as username.
    if (el.form && el.form.querySelector('input[type="password"]')) {
      const t = (el.type || 'text').toLowerCase();
      return ['text', 'email', 'tel', ''].includes(t) && !IGNORED_RE.test(fieldSignals(el));
    }
    return false;
  }

  /**
   * Framework-safe value assignment (works with React, Vue, Angular, and plain HTML).
   */
  function setNativeInputValue(input, value) {
    const proto = Object.getPrototypeOf(input);
    const descriptor =
      Object.getOwnPropertyDescriptor(proto, 'value') ||
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
    if (descriptor && typeof descriptor.set === 'function') {
      descriptor.set.call(input, value);
    } else {
      input.value = value;
    }
    input.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
    input.dispatchEvent(new Event('change', { bubbles: true, composed: true }));
  }

  function applyCredentialFill(credential, manual) {
    const targetInput =
      (document.activeElement && document.activeElement.tagName === 'INPUT'
        ? document.activeElement
        : null) || lastFocusedLoginField;
    const fields = findLoginFields(targetInput);
    const accountValue = credential.username || credential.email || '';
    const emailValue = credential.email || credential.username || '';
    const passwordValue = credential.password || '';

    let filled = 0;

    if (accountValue && fields.usernameFields.length > 0) {
      setNativeInputValue(fields.usernameFields[0], accountValue);
      filled++;
    }
    if (emailValue && fields.emailFields.length > 0) {
      setNativeInputValue(fields.emailFields[0], emailValue);
      filled++;
    }
    if (passwordValue && fields.passwordFields.length > 0) {
      setNativeInputValue(fields.passwordFields[0], passwordValue);
      filled++;
    }

    // Manual autofill fallback when automatic field classification missed a custom input.
    if (filled === 0 && manual && targetInput && isVisible(targetInput)) {
      if (isPasswordInput(targetInput) && passwordValue) {
        setNativeInputValue(targetInput, passwordValue);
        filled++;
      } else if (accountValue) {
        setNativeInputValue(targetInput, accountValue);
        filled++;
      }
    }

    if (filled > 0) {
      showFillBanner(
        `Filled "${credential.title || 'Login'}" (${accountValue || credential.matchedTarget}) via PASSNEST`
      );
    }

    return {
      ok: filled > 0,
      filledCount: filled,
      status: filled > 0 ? 'filled' : 'no_fields',
      message:
        filled > 0
          ? `Filled ${filled} field(s) for ${credential.matchedTarget}.`
          : 'No visible username or password field was found on this page. Click inside a field and try Manual Fill.',
    };
  }

  function removePopover() {
    if (popoverHost && popoverHost.parentNode) {
      popoverHost.parentNode.removeChild(popoverHost);
    }
    popoverHost = null;
  }

  function showFillBanner(text) {
    const host = document.createElement('div');
    host.style.position = 'fixed';
    host.style.bottom = '16px';
    host.style.right = '16px';
    host.style.zIndex = '2147483647';
    const shadow = host.attachShadow({ mode: 'closed' });
    const box = document.createElement('div');
    box.textContent = text;
    box.style.cssText = [
      'background:#0F1E2E',
      'color:#F1F5F9',
      'border:1px solid #26A69A',
      'border-radius:8px',
      'padding:10px 14px',
      'font:600 12px/1.4 system-ui,-apple-system,Segoe UI,sans-serif',
      'box-shadow:0 6px 24px rgba(0,0,0,0.35)',
    ].join(';');
    shadow.appendChild(box);
    document.documentElement.appendChild(host);
    setTimeout(() => {
      if (host.parentNode) host.parentNode.removeChild(host);
    }, 3200);
  }

  function renderPopover(anchorInput, response) {
    removePopover();
    if (!anchorInput || !isVisible(anchorInput)) return;

    const rect = anchorInput.getBoundingClientRect();
    const host = document.createElement('div');
    host.style.position = 'fixed';
    host.style.left = `${Math.max(8, Math.min(rect.left, window.innerWidth - 300))}px`;
    host.style.top = `${Math.min(rect.bottom + 4, window.innerHeight - 220)}px`;
    host.style.zIndex = '2147483647';
    popoverHost = host;

    const shadow = host.attachShadow({ mode: 'closed' });
    const style = document.createElement('style');
    style.textContent = `
      .pn-box {
        width: 286px;
        background: #131C26;
        color: #F1F5F9;
        border: 1px solid #263445;
        border-radius: 10px;
        box-shadow: 0 10px 28px rgba(0, 0, 0, 0.42);
        font-family: system-ui, -apple-system, "Segoe UI", sans-serif;
        overflow: hidden;
      }
      .pn-head {
        display: flex;
        align-items: center;
        justify-content: space-between;
        padding: 8px 10px;
        background: #0F1E2E;
        border-bottom: 1px solid #263445;
        font-size: 11px;
        font-weight: 700;
        letter-spacing: 0.4px;
        color: #5EEAD4;
      }
      .pn-close {
        background: transparent;
        border: none;
        color: #94A3B8;
        cursor: pointer;
        font-size: 14px;
        padding: 0 4px;
      }
      .pn-item {
        width: 100%;
        text-align: left;
        background: transparent;
        border: none;
        border-bottom: 1px solid #1B2735;
        color: #F1F5F9;
        padding: 9px 10px;
        cursor: pointer;
        display: block;
      }
      .pn-item:hover {
        background: #1B2735;
      }
      .pn-title {
        font-size: 12.5px;
        font-weight: 600;
        margin-bottom: 2px;
      }
      .pn-sub {
        font-size: 11px;
        color: #94A3B8;
        word-break: break-all;
      }
      .pn-msg {
        padding: 10px;
        font-size: 12px;
        color: #CBD5E1;
        line-height: 1.4;
      }
      .pn-btn {
        margin-top: 8px;
        background: #26A69A;
        color: #06231F;
        border: none;
        border-radius: 6px;
        padding: 6px 10px;
        font-weight: 700;
        font-size: 11.5px;
        cursor: pointer;
      }
    `;
    shadow.appendChild(style);

    const box = document.createElement('div');
    box.className = 'pn-box';

    const head = document.createElement('div');
    head.className = 'pn-head';
    const headTitle = document.createElement('span');
    headTitle.textContent = `PASSNEST · ${window.location.hostname}`;
    const closeBtn = document.createElement('button');
    closeBtn.className = 'pn-close';
    closeBtn.textContent = '×';
    closeBtn.type = 'button';
    closeBtn.addEventListener('mousedown', (e) => {
      e.preventDefault();
      removePopover();
    });
    head.appendChild(headTitle);
    head.appendChild(closeBtn);
    box.appendChild(head);

    if (response && response.ok && Array.isArray(response.matches) && response.matches.length > 0) {
      response.matches.slice(0, 6).forEach((m) => {
        const btn = document.createElement('button');
        btn.className = 'pn-item';
        btn.type = 'button';
        const titleEl = document.createElement('div');
        titleEl.className = 'pn-title';
        titleEl.textContent = m.title || 'Saved login';
        const subEl = document.createElement('div');
        subEl.className = 'pn-sub';
        subEl.textContent = `${m.username || m.email || 'Account'} · ${m.matchLabel || ''}`;
        btn.appendChild(titleEl);
        btn.appendChild(subEl);
        btn.addEventListener('mousedown', (e) => {
          e.preventDefault();
          sendBgMessage({ type: 'PASSNEST_GET_CREDENTIAL', recordId: m.id }).then((credRes) => {
            if (credRes && credRes.ok && credRes.credential) {
              applyCredentialFill(credRes.credential, false);
            }
            removePopover();
          });
        });
        box.appendChild(btn);
      });
    } else if (response && response.status === 'locked') {
      const msg = document.createElement('div');
      msg.className = 'pn-msg';
      msg.textContent = 'Your PASSNEST vault is locked. Unlock it to autofill.';
      const unlockBtn = document.createElement('button');
      unlockBtn.className = 'pn-btn';
      unlockBtn.type = 'button';
      unlockBtn.textContent = 'Open PASSNEST';
      unlockBtn.addEventListener('mousedown', (e) => {
        e.preventDefault();
        sendBgMessage({ type: 'PASSNEST_FOCUS_APP' });
        removePopover();
      });
      msg.appendChild(document.createElement('br'));
      msg.appendChild(unlockBtn);
      box.appendChild(msg);
    } else {
      // Do not clutter pages when app is closed or no match exists — only show in popup.
      return;
    }

    shadow.appendChild(box);
    document.documentElement.appendChild(host);
  }

  function sendBgMessage(payload) {
    return new Promise((resolve) => {
      try {
        const p = api.runtime.sendMessage(payload, (res) => resolve(res));
        if (p && typeof p.then === 'function') {
          p.then(resolve).catch(() => resolve(null));
        }
      } catch (_) {
        resolve(null);
      }
    });
  }

  function handleFieldFocus(el) {
    if (!isCandidateLoginInput(el)) return;
    activeInput = el;
    lastFocusedLoginField = el;
    sendBgMessage({ type: 'PASSNEST_LIST_MATCHES' }).then((res) => {
      if (activeInput === el && res) {
        renderPopover(el, res);
      }
    });
  }

  document.addEventListener(
    'focusin',
    (e) => {
      const target = e.target;
      if (target && target.tagName === 'INPUT') {
        handleFieldFocus(target);
      }
    },
    true
  );

  document.addEventListener(
    'mousedown',
    (e) => {
      if (popoverHost && !popoverHost.contains(e.target) && e.target !== activeInput) {
        removePopover();
      }
    },
    true
  );

  window.addEventListener('scroll', removePopover, true);
  window.addEventListener('resize', removePopover, true);

  // Observe dynamically revealed password inputs (multi-step login forms).
  const observer = new MutationObserver(() => {
    const focused = document.activeElement;
    if (focused && focused.tagName === 'INPUT' && focused !== activeInput && isCandidateLoginInput(focused)) {
      handleFieldFocus(focused);
    }
  });
  observer.observe(document.documentElement || document.body, {
    childList: true,
    subtree: true,
  });

  api.runtime.onMessage.addListener((message, _sender, sendResponse) => {
    if (message && message.type === 'PASSNEST_APPLY_FILL' && message.credential) {
      const result = applyCredentialFill(message.credential, Boolean(message.manual));
      removePopover();
      sendResponse(result);
      return true;
    }
    return false;
  });
})();
