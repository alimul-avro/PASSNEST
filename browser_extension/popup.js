const api = typeof browser !== 'undefined' ? browser : chrome;

const statusBadge = document.getElementById('statusBadge');
const siteHost = document.getElementById('siteHost');
const content = document.getElementById('content');
const feedback = document.getElementById('feedback');
const refreshBtn = document.getElementById('refreshBtn');

function sendMessage(payload) {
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

function setBadge(label, kind) {
  statusBadge.textContent = label;
  statusBadge.className = `badge badge-${kind}`;
}

function showFeedback(text, ok) {
  feedback.textContent = text;
  feedback.className = `feedback ${ok ? 'ok' : 'err'}`;
}

function clearFeedback() {
  feedback.className = 'feedback hidden';
  feedback.textContent = '';
}

function renderMessageBox(title, body, buttonText, onClick) {
  content.innerHTML = '';
  const box = document.createElement('div');
  box.className = 'empty';
  const strong = document.createElement('strong');
  strong.textContent = title;
  const p = document.createElement('p');
  p.textContent = body;
  box.appendChild(strong);
  box.appendChild(p);
  if (buttonText && onClick) {
    const actions = document.createElement('div');
    actions.className = 'actions';
    const btn = document.createElement('button');
    btn.className = 'btn btn-primary';
    btn.type = 'button';
    btn.textContent = buttonText;
    btn.addEventListener('click', onClick);
    actions.appendChild(btn);
    box.appendChild(actions);
  }
  content.appendChild(box);
}

function renderMatches(matches) {
  content.innerHTML = '';
  matches.forEach((item) => {
    const card = document.createElement('div');
    card.className = 'card';

    const title = document.createElement('div');
    title.className = 'card-title';
    title.textContent = item.title || 'Saved login';

    const sub = document.createElement('div');
    sub.className = 'card-sub';
    sub.textContent = item.username || item.email || 'No username';

    const pill = document.createElement('span');
    pill.className = 'match-pill';
    pill.textContent = item.matchLabel || 'Verified match';

    const actions = document.createElement('div');
    actions.className = 'actions';

    const fillBtn = document.createElement('button');
    fillBtn.className = 'btn btn-primary';
    fillBtn.type = 'button';
    fillBtn.textContent = 'Fill login';
    fillBtn.addEventListener('click', async () => {
      clearFeedback();
      const res = await sendMessage({
        type: 'PASSNEST_FILL_ACTIVE_TAB',
        recordId: item.id,
        manual: false,
      });
      if (res && res.ok) {
        showFeedback(res.message || 'Credentials filled.', true);
      } else {
        showFeedback(
          (res && res.message) || 'Could not detect a login form. Try Manual Fill.',
          false
        );
      }
    });

    const manualBtn = document.createElement('button');
    manualBtn.className = 'btn btn-secondary';
    manualBtn.type = 'button';
    manualBtn.textContent = 'Manual fill';
    manualBtn.addEventListener('click', async () => {
      clearFeedback();
      const res = await sendMessage({
        type: 'PASSNEST_FILL_ACTIVE_TAB',
        recordId: item.id,
        manual: true,
      });
      if (res && res.ok) {
        showFeedback(res.message || 'Filled focused field.', true);
      } else {
        showFeedback(
          (res && res.message) || 'Focus a username or password field first.',
          false
        );
      }
    });

    actions.appendChild(fillBtn);
    actions.appendChild(manualBtn);

    card.appendChild(title);
    card.appendChild(sub);
    card.appendChild(pill);
    card.appendChild(actions);
    content.appendChild(card);
  });
}

async function loadState() {
  clearFeedback();
  setBadge('Checking…', 'muted');

  const res = await sendMessage({ type: 'PASSNEST_LIST_MATCHES' });
  if (!res) {
    setBadge('Error', 'danger');
    renderMessageBox(
      'Extension communication failed',
      'Reload the PASSNEST extension and ensure PASSNEST desktop is open.'
    );
    return;
  }

  if (res.normalizedHost) {
    siteHost.textContent = res.normalizedHost;
  } else {
    siteHost.textContent = '—';
  }

  if (res.ok) {
    setBadge('Unlocked', 'ok');
    const matches = Array.isArray(res.matches) ? res.matches : [];
    if (matches.length === 0) {
      renderMessageBox(
        'No matching credentials',
        `No saved login in PASSNEST matches ${res.normalizedHost || 'this site'}. PASSNEST never autofills across unrelated domains.`
      );
    } else {
      renderMatches(matches);
    }
    return;
  }

  switch (res.status) {
    case 'locked':
      setBadge('Vault locked', 'warn');
      renderMessageBox(
        'PASSNEST vault is locked',
        'Unlock your PASSNEST desktop vault with your master passphrase or Windows Hello, then click Refresh.',
        'Open PASSNEST',
        () => sendMessage({ type: 'PASSNEST_FOCUS_APP' })
      );
      break;
    case 'app_not_running':
      setBadge('App closed', 'warn');
      renderMessageBox(
        'PASSNEST is not running',
        'Launch the PASSNEST Windows application and unlock your vault to use autofill.'
      );
      break;
    case 'unsupported_page':
      setBadge('Not a website', 'muted');
      renderMessageBox(
        'Unsupported page',
        'Navigate to an http:// or https:// login page to view matching PASSNEST credentials.'
      );
      break;
    case 'unauthorized_origin':
      setBadge('Not authorized', 'danger');
      renderMessageBox(
        'Extension ID not authorized',
        'Open PASSNEST → Autofill → Windows Browser Extension Setup and register this browser extension.'
      );
      break;
    default:
      setBadge('Disconnected', 'danger');
      renderMessageBox(
        'Native Messaging host unavailable',
        res.message ||
          'Open PASSNEST → Autofill and click "Register Native Messaging Host" for your browser.'
      );
      break;
  }
}

refreshBtn.addEventListener('click', loadState);
loadState();
