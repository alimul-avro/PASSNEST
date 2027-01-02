/**
 * PASSNEST Autofill — Content Script.
 *
 * Finds the fields for logins, new passwords and one-time codes, offers what
 * fits, and fills it in after a click. Notices logins that PASSNEST doesn't
 * know yet and offers to save them. Never logs what is in the fields.
 */

(function () {
  if (window.__passnestAutofillLoaded) return;
  window.__passnestAutofillLoaded = true;

  const api = chrome; // Firefox has it too
  const ui = globalThis.PassnestUi;

  const IGNORED_RE = /(^|[^a-z])(search|query|find|filter|captcha|promo|coupon|card|cvv|cvc|zip|postal)([^a-z]|$)/i;
  const USER_RE = /(user|login|account|identifier|signin|sign[_-]?in|handle|member)/i;
  const EMAIL_RE = /(e-?mail)/i;
  const CODE_RE = /(one[-_ ]?time|otp|totp|2fa|mfa|two[-_ ]?factor|auth(entication|enticator)?[-_ ]?code|verification[-_ ]?code|security[-_ ]?code)/i;

  let activeInput = null;
  let popover = null;
  let lastFocusedField = null;
  // Fields stay password fields while the page shows their text.
  const passwordInputs = new WeakSet();

  // ---------------------------------------------------------------- fields

  function isVisible(el) {
    if (!el || !el.isConnected || el.disabled || el.readOnly) return false;
    const style = window.getComputedStyle(el);
    if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') {
      return false;
    }
    const rect = el.getBoundingClientRect();
    return rect.width >= 16 && rect.height >= 12;
  }

  const autocompleteOf = (input) => (input.getAttribute('autocomplete') || '').toLowerCase();

  function fieldSignals(input) {
    return [
      input.name || '',
      input.id || '',
      input.placeholder || '',
      input.getAttribute('aria-label') || '',
      autocompleteOf(input),
    ].join(' ');
  }

  function isTextual(input) {
    return ['text', 'email', 'tel', 'number', ''].includes((input.type || 'text').toLowerCase());
  }

  function isCodeInput(input) {
    if (!input || input.tagName !== 'INPUT') return false;
    if (autocompleteOf(input) === 'one-time-code') return true;
    return (isTextual(input) || input.type === 'password') && CODE_RE.test(fieldSignals(input));
  }

  function isPasswordInput(input) {
    if (!input || input.tagName !== 'INPUT' || isCodeInput(input)) return false;
    const ac = autocompleteOf(input);
    if (input.type === 'password' || ac === 'current-password' || ac === 'new-password') {
      passwordInputs.add(input);
      return true;
    }
    return passwordInputs.has(input);
  }

  function isEmailInput(input) {
    if (!input || input.tagName !== 'INPUT' || isPasswordInput(input) || !isTextual(input)) return false;
    const sig = fieldSignals(input);
    if (IGNORED_RE.test(sig) || isCodeInput(input)) return false;
    return input.type === 'email' || autocompleteOf(input) === 'email' || EMAIL_RE.test(sig);
  }

  function isUsernameInput(input) {
    if (!input || input.tagName !== 'INPUT' || isPasswordInput(input) || !isTextual(input)) return false;
    const sig = fieldSignals(input);
    if (IGNORED_RE.test(sig) || isCodeInput(input)) return false;
    return autocompleteOf(input).includes('username') || isEmailInput(input) || USER_RE.test(sig);
  }

  function findLoginFields(contextInput) {
    const scope = (contextInput && contextInput.form) || document;
    const allInputs = Array.from(scope.querySelectorAll('input')).filter(isVisible);

    const passwordFields = allInputs.filter(isPasswordInput);
    const emailFields = allInputs.filter(isEmailInput);
    const usernameFields = allInputs.filter((i) => !isEmailInput(i) && isUsernameInput(i));

    // Without a named user name field, take the closest text field above the
    // password.
    if (passwordFields.length > 0 && usernameFields.length === 0 && emailFields.length === 0) {
      for (let i = allInputs.indexOf(passwordFields[0]) - 1; i >= 0; i--) {
        const candidate = allInputs[i];
        if (isTextual(candidate) && !IGNORED_RE.test(fieldSignals(candidate)) && !isCodeInput(candidate)) {
          usernameFields.push(candidate);
          break;
        }
      }
    }
    return { usernameFields, emailFields, passwordFields };
  }

  /** The password fields that take a new password. */
  function newPasswordFields(input) {
    const fields = findLoginFields(input).passwordFields;
    const marked = fields.filter((f) => autocompleteOf(f) === 'new-password');
    if (marked.length > 0) return marked;
    if (fields.length === 2) return fields;
    if (fields.length === 3) return fields.slice(1); // old, new, repeat
    return [];
  }

  function kindOf(el) {
    if (!el || el.tagName !== 'INPUT' || !isVisible(el)) return null;
    if (isCodeInput(el)) return 'code';
    if (isPasswordInput(el) || isUsernameInput(el)) return 'login';
    if (el.form && el.form.querySelector('input[type="password"]') &&
        isTextual(el) && !IGNORED_RE.test(fieldSignals(el))) {
      return 'login';
    }
    return null;
  }

  /** Sets a value so that React, Vue, Angular and plain pages notice it. */
  function setNativeInputValue(input, value) {
    const descriptor = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
    descriptor.set.call(input, value);
    input.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
    input.dispatchEvent(new Event('change', { bubbles: true, composed: true }));
  }

  function targetField() {
    const active = document.activeElement;
    return (active && active.tagName === 'INPUT' ? active : null) || lastFocusedField;
  }

  // --------------------------------------------------------------- filling

  function applyCredentialFill(credential, manual) {
    const targetInput = targetField();
    const fields = findLoginFields(targetInput);
    const accountValue = credential.username || credential.email || '';
    const emailValue = credential.email || credential.username || '';
    const passwordValue = credential.password || '';
    let filled = 0;

    function fill(input, value) {
      setNativeInputValue(input, value);
      filled++;
    }

    if (accountValue && fields.usernameFields.length > 0) fill(fields.usernameFields[0], accountValue);
    if (emailValue && fields.emailFields.length > 0) fill(fields.emailFields[0], emailValue);
    if (passwordValue && fields.passwordFields.length > 0) {
      const current = fields.passwordFields.find((f) => autocompleteOf(f) === 'current-password');
      fill(current || fields.passwordFields[0], passwordValue);
    }

    // The person points at a field that wasn't recognized.
    if (filled === 0 && manual && targetInput && isVisible(targetInput)) {
      if (isPasswordInput(targetInput) && passwordValue) fill(targetInput, passwordValue);
      else if (accountValue) fill(targetInput, accountValue);
    }

    if (filled > 0) {
      ui.notice(`Filled in "${credential.title || 'Login'}" (${accountValue || credential.matchedTarget}).`);
    }
    return {
      ok: filled > 0,
      filledCount: filled,
      status: filled > 0 ? 'filled' : 'no_fields',
      message:
        filled > 0
          ? `Filled ${filled} field(s) for ${credential.matchedTarget}.`
          : 'No user name or password field was found on this page. Click into a field and try "Fill this field".',
    };
  }

  function applyCode(code) {
    const focused = targetField();
    const inputs = Array.from(document.querySelectorAll('input')).filter(isVisible);
    const start = focused && isCodeInput(focused) ? focused : inputs.find(isCodeInput) || focused;
    if (!start) return { ok: false, message: 'No field for the code was found.' };

    // Some pages have one field for each digit.
    const singles = inputs.filter((i) => i.maxLength === 1 && (isTextual(i) || i.type === 'password'));
    if (singles.length === code.length && (start.maxLength === 1 || singles.includes(start))) {
      singles.forEach((input, index) => setNativeInputValue(input, code[index]));
    } else {
      setNativeInputValue(start, code);
    }
    return { ok: true, message: 'Filled in the code.' };
  }

  async function fillCode(recordId) {
    const answer = await send({ type: 'PASSNEST_GET_CODE', recordId });
    return answer && answer.ok ? applyCode(answer.code) : answer || { ok: false };
  }

  async function fillNewPassword(input) {
    const answer = await send({ type: 'PASSNEST_GENERATE' });
    if (!answer || !answer.ok) return answer || { ok: false };
    const wanted = newPasswordFields(input);
    const fields = wanted.length > 0 ? wanted : input && isPasswordInput(input) ? [input] : [];
    if (fields.length === 0) return { ok: false, message: 'Click into the field for the new password first.' };
    fields.forEach((field) => setNativeInputValue(field, answer.password));
    ui.notice('Filled in a new password. PASSNEST asks to save it when you send the form.');
    return { ok: true, message: 'Filled in a new password.' };
  }

  // --------------------------------------------------------------- popover

  function removePopover() {
    if (popover) popover.close();
    popover = null;
  }

  function addItem(list, onClick, title, sub, action) {
    const item = ui.el('button', 'item');
    item.append(ui.el('div', 'title', title), ui.el('div', 'sub', sub));
    onClick(item, () => {
      removePopover();
      action();
    });
    list.append(item);
  }

  function renderPopover(input, kind, response) {
    removePopover();
    if (!isVisible(input) || window.innerWidth < 220) return;
    const matches = response.ok && Array.isArray(response.matches) ? response.matches : [];
    const offersNew = response.ok && kind === 'login' && newPasswordFields(input).includes(input);
    const useful = matches.filter((m) => (kind === 'code' ? m.hasCode : true));
    const locked = response.status === 'locked';
    if (useful.length === 0 && kind !== 'login' && !locked) return;

    const rect = input.getBoundingClientRect();
    const place = {
      left: Math.max(8, Math.min(rect.left, window.innerWidth - 310)),
      top: Math.max(8, Math.min(rect.bottom + 4, window.innerHeight - 200)),
    };
    // With nothing but the search to offer, the box must not cover the next field.
    if (useful.length === 0 && !offersNew && !locked) {
      if (rect.right + 316 <= window.innerWidth) {
        place.left = rect.right + 6;
        place.top = Math.max(8, rect.top);
      } else if (rect.top >= 110) {
        place.top = rect.top - 102;
      } else {
        return;
      }
    }
    popover = ui.show(`PASSNEST · ${window.location.hostname}`, place, (box, onClick) => {
      if (window.location.protocol === 'http:' && window.location.hostname !== 'localhost') {
        box.append(ui.el('div', 'warn', 'This page is not encrypted. Others in the network can read what you send.'));
      }
      if (locked) {
        box.append(ui.el('div', 'msg', 'Your vault is locked.'));
        const row = ui.el('div', 'row');
        const button = ui.el('button', 'btn main', 'Unlock PASSNEST');
        onClick(button, () => {
          send({ type: 'PASSNEST_FOCUS_APP' });
          removePopover();
        });
        row.append(button);
        box.append(row);
        return;
      }
      const list = ui.el('div', 'list');
      box.append(list);
      if (offersNew) {
        addItem(list, onClick, 'Use a strong new password', 'Made by PASSNEST just now', () => fillNewPassword(input));
      }
      for (const m of useful) {
        const account = m.username || m.email || 'No user name';
        if (kind === 'code') {
          addItem(list, onClick, `Code for ${m.title || 'login'}`, account, () => fillCode(m.id));
        } else {
          addItem(list, onClick, m.title || 'Saved login', `${account} · ${m.matchLabel || ''}`, async () => {
            const answer = await send({ type: 'PASSNEST_GET_CREDENTIAL', recordId: m.id });
            if (answer && answer.ok && answer.credential) applyCredentialFill(answer.credential, false);
          });
        }
      }
      if (kind === 'login') {
        addItem(list, onClick, '🔍 Search PASSNEST…', 'Find any login by name', async () => {
          const answer = await send({ type: 'PASSNEST_OPEN_SEARCH' });
          if (!answer || !answer.ok) ui.notice('Click the PASSNEST icon next to the address bar to search.');
        });
      }
    });
  }

  function send(payload) {
    return new Promise((resolve) => {
      try {
        api.runtime.sendMessage(payload, (answer) => {
          void api.runtime.lastError;
          resolve(answer || null);
        });
      } catch (_) {
        resolve(null);
      }
    });
  }

  async function handleFieldFocus(el) {
    const kind = kindOf(el);
    if (!kind) return;
    activeInput = el;
    lastFocusedField = el;
    const response = await send({ type: 'PASSNEST_LIST_MATCHES' });
    if (response && activeInput === el) renderPopover(el, kind, response);
  }

  document.addEventListener('focusin', (e) => {
    if (e.target && e.target.tagName === 'INPUT') handleFieldFocus(e.target);
  }, true);

  document.addEventListener('mousedown', (e) => {
    if (popover && e.target !== popover.host && e.target !== activeInput) removePopover();
  }, true);

  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') removePopover();
  }, true);

  window.addEventListener('scroll', removePopover, true);
  window.addEventListener('resize', removePopover, true);

  // Logins in several steps put the focus into fields that appear later.
  const observer = new MutationObserver(() => {
    const focused = document.activeElement;
    if (focused && focused.tagName === 'INPUT' && focused !== activeInput && kindOf(focused)) {
      handleFieldFocus(focused);
    }
  });
  observer.observe(document.documentElement, { childList: true, subtree: true });

  // ---------------------------------------------------------------- saving

  let lastSent = '';

  /** Reads what the person is about to send, and lets PASSNEST compare it. */
  function noticeLogin(origin) {
    const scope = (origin && origin.form) || (origin && origin.tagName === 'FORM' ? origin : document);
    const inputs = Array.from(scope.querySelectorAll('input'));
    const filled = inputs.filter((i) => isPasswordInput(i) && i.value);
    const first = filled[0] || inputs.find((i) => isUsernameInput(i) && i.value);
    if (!first) return;
    const fields = findLoginFields(first);
    const named = [...fields.usernameFields, ...fields.emailFields].find((i) => i.value);
    const username = named ? named.value.trim() : '';

    let password = '';
    if (filled.length > 0) {
      const marked = filled.find((i) => autocompleteOf(i) === 'new-password');
      password = (marked || (filled.length > 1 ? filled[1] : filled[0])).value;
    }
    const key = JSON.stringify([username, password]);
    if ((!username && !password) || key === lastSent) return;
    lastSent = key;
    send({ type: 'PASSNEST_LOGIN_SENT', username, password, isChange: filled.length > 1 });
    if (password) setTimeout(offerToSave, 2000);
  }

  document.addEventListener('submit', (e) => noticeLogin(e.target), true);
  document.addEventListener('click', (e) => {
    const button = e.isTrusted && e.target instanceof Element &&
      e.target.closest('button, input[type="submit"], input[type="button"], [role="button"]');
    if (button) noticeLogin(button);
  }, true);
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && e.isTrusted && e.target instanceof HTMLInputElement) noticeLogin(e.target);
  }, true);

  let asking = false;

  async function offerToSave() {
    if (window !== window.top || asking) return;
    asking = true;
    try {
      const passwordLeft = Array.from(document.querySelectorAll('input')).some(
        (i) => isPasswordInput(i) && isVisible(i)
      );
      const waiting = await send({ type: 'PASSNEST_PENDING_SAVE' });
      // While the password field is still there, the login probably failed.
      if (!waiting || !waiting.ok || (passwordLeft && !waiting.isChange)) return;
      const account = waiting.username ? ` for ${waiting.username}` : '';
      const question = waiting.status === 'changed'
        ? `Update the password of "${waiting.title}"${account}?`
        : `Save the login${account} on ${waiting.host}?`;
      const hint = waiting.status === 'locked' ? ' Unlock PASSNEST first.' : '';
      for (;;) {
        const choice = await ui.ask('PASSNEST', question + hint, [
          waiting.status === 'changed' ? 'Update' : 'Save',
          'Not now',
          'Never on this site',
        ]);
        if (choice !== 0) {
          send({ type: 'PASSNEST_DROP_SAVE', never: choice === 2 });
          return;
        }
        const answer = await send({ type: 'PASSNEST_CONFIRM_SAVE' });
        if (answer && answer.ok) {
          ui.notice('Saved in PASSNEST.');
          return;
        }
        if (!answer || answer.status !== 'locked') {
          ui.notice((answer && answer.message) || 'PASSNEST could not save it.');
          return;
        }
        send({ type: 'PASSNEST_FOCUS_APP' });
      }
    } finally {
      asking = false;
    }
  }

  // The page after the login asks for the answer.
  setTimeout(offerToSave, 600);

  // ------------------------------------------------- popup and shortcuts

  async function runCommand(command) {
    const input = targetField() || Array.from(document.querySelectorAll('input')).find(kindOf);
    if (command === 'generate-password') return fillNewPassword(input);
    const list = await send({ type: 'PASSNEST_LIST_MATCHES' });
    if (!list) return { ok: false };
    const wantsCode = command === 'fill-code';
    const matches = (list.matches || []).filter((m) => !wantsCode || m.hasCode);
    if (matches.length === 1) {
      if (wantsCode) return fillCode(matches[0].id);
      const answer = await send({ type: 'PASSNEST_GET_CREDENTIAL', recordId: matches[0].id });
      return answer && answer.ok ? applyCredentialFill(answer.credential, true) : answer;
    }
    if (input && (matches.length > 1 || list.status === 'locked')) {
      activeInput = input;
      renderPopover(input, wantsCode ? 'code' : 'login', list);
    } else {
      ui.notice(list.message || 'PASSNEST has nothing for this website.');
    }
    return { ok: true };
  }

  api.runtime.onMessage.addListener((message, _sender, sendResponse) => {
    if (!message) return false;
    switch (message.type) {
      case 'PASSNEST_APPLY_FILL':
        removePopover();
        sendResponse(applyCredentialFill(message.credential, Boolean(message.manual)));
        return true;
      case 'PASSNEST_APPLY_CODE':
        removePopover();
        sendResponse(applyCode(message.code));
        return true;
      case 'PASSNEST_COMMAND':
        runCommand(message.command).then((answer) => sendResponse(answer || { ok: false }));
        return true;
      default:
        return false;
    }
  });
})();
