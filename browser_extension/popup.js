const api = chrome;

const $ = (id) => document.getElementById(id);
const statusBadge = $('statusBadge');
const siteHost = $('siteHost');
const content = $('content');
const feedback = $('feedback');

function send(payload) {
  return new Promise((resolve) => {
    api.runtime.sendMessage(payload, (answer) => {
      void api.runtime.lastError;
      resolve(answer || null);
    });
  });
}

function setBadge(label, kind) {
  statusBadge.textContent = label;
  statusBadge.className = `badge badge-${kind}`;
  $('lockBtn').hidden = kind !== 'ok';
}

function showAnswer(answer, good) {
  const ok = Boolean(answer && answer.ok);
  feedback.textContent = (answer && answer.message) || (ok ? good : 'That did not work.');
  feedback.className = `feedback ${ok ? 'ok' : 'err'}`;
}

function clearFeedback() {
  feedback.className = 'feedback hidden';
  feedback.textContent = '';
}

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text) node.textContent = text;
  return node;
}

function button(label, kind, action) {
  const node = el('button', `btn btn-${kind}`, label);
  node.type = 'button';
  node.addEventListener('click', async () => {
    clearFeedback();
    showAnswer(await action(), 'Done.');
  });
  return node;
}

function showMessage(title, body, label, action) {
  const box = el('div', 'empty');
  box.append(el('strong', '', title), el('p', '', body));
  if (label) {
    const actions = el('div', 'actions');
    actions.append(button(label, 'primary', action));
    box.append(actions);
  }
  content.replaceChildren(box);
}

function showMatches(matches) {
  content.replaceChildren(
    ...matches.map((item) => {
      const card = el('div', 'card');
      const fill = (manual) => () =>
        send({ type: 'PASSNEST_FILL_ACTIVE_TAB', recordId: item.id, manual });
      const actions = el('div', 'actions');
      if (item.hasPassword || item.username || item.email) {
        actions.append(button('Fill in', 'primary', fill(false)));
      }
      if (item.hasCode) {
        actions.append(
          button('Fill code', 'secondary', () =>
            send({ type: 'PASSNEST_FILL_CODE_ACTIVE_TAB', recordId: item.id })
          )
        );
      }
      actions.append(button('Fill this field', 'secondary', fill(true)));
      const pills = el('div');
      pills.append(el('span', 'match-pill', item.matchLabel || 'Match'));
      if (item.hasPasskey) pills.append(el('span', 'match-pill', 'Passkey'));
      card.append(
        el('div', 'card-title', item.title || 'Saved login'),
        el('div', 'card-sub', item.username || item.email || 'No user name'),
        pills,
        actions
      );
      return card;
    })
  );
}

let searchCount = 0;

/** Finds logins of any website. One that isn't made for this page needs a second click. */
async function search() {
  const text = $('search').value.trim();
  const count = ++searchCount;
  clearFeedback();
  if (!text) {
    await loadState();
    return;
  }
  const answer = await send({ type: 'PASSNEST_SEARCH', text });
  if (count !== searchCount) return;
  if (!answer || !answer.ok) {
    await loadState();
    return;
  }
  const results = Array.isArray(answer.results) ? answer.results : [];
  if (results.length === 0) {
    showMessage('Nothing found', 'No login has these words in its name, website or user name.');
    return;
  }
  const here = siteHost.textContent;
  content.replaceChildren(
    ...results.map((item) => {
      const card = el('div', 'card');
      const actions = el('div', 'actions');
      const fill = (confirmed) => send({ type: 'PASSNEST_FILL_ACTIVE_TAB', recordId: item.id, confirmed });
      if (item.belongsHere) {
        actions.append(button('Fill in', 'primary', () => fill(false)));
      } else {
        const first = el('button', 'btn btn-secondary', 'Fill in');
        first.type = 'button';
        first.addEventListener('click', () => {
          const warning = el(
            'p',
            'card-sub',
            `This login is for ${item.website || 'no website'}, and this page is ${here}. Continue only if you trust this page.`
          );
          actions.replaceChildren(button('Fill in anyway', 'primary', () => fill(true)));
          actions.before(warning);
        });
        actions.append(first);
      }
      card.append(
        el('div', 'card-title', item.title || 'Saved login'),
        el('div', 'card-sub', [item.username, item.website].filter(Boolean).join(' · ') || 'No user name'),
        actions
      );
      return card;
    })
  );
}

let searchTimer = 0;
$('search').addEventListener('input', () => {
  clearTimeout(searchTimer);
  searchTimer = setTimeout(search, 120);
});

async function loadState() {
  clearFeedback();
  setBadge('Checking…', 'muted');
  const answer = await send({ type: 'PASSNEST_LIST_MATCHES' });
  siteHost.textContent = (answer && answer.normalizedHost) || '—';
  await showSettings(answer && answer.normalizedHost);
  $('searchBar').hidden = !(answer && answer.ok);

  if (answer && answer.ok) {
    setBadge('Unlocked', 'ok');
    $('search').focus();
    const matches = Array.isArray(answer.matches) ? answer.matches : [];
    if (matches.length > 0) {
      showMatches(matches);
    } else {
      showMessage(
        'No login for this website',
        'Log in as usual, and PASSNEST offers to save it. To use a login of another website, search for it above.'
      );
    }
    return;
  }

  const focus = () => send({ type: 'PASSNEST_FOCUS_APP' });
  switch (answer && answer.status) {
    case 'locked':
      setBadge('Locked', 'warn');
      showMessage('Your vault is locked', 'Unlock it in PASSNEST, then press Refresh.', 'Open PASSNEST', focus);
      break;
    case 'app_not_running':
      setBadge('Closed', 'warn');
      showMessage('PASSNEST is not running', 'Start PASSNEST on this PC and unlock your vault.');
      break;
    case 'unsupported_page':
      setBadge('No website', 'muted');
      showMessage('Nothing to fill in here', 'Open the login page of a website.');
      break;
    case 'unauthorized_origin':
      setBadge('Not allowed', 'danger');
      showMessage(
        'PASSNEST doesn\'t know this extension',
        'Open PASSNEST → Autofill and register the ID of this extension.'
      );
      break;
    default:
      setBadge('Not connected', 'danger');
      showMessage(
        'PASSNEST can\'t be reached',
        'Open PASSNEST → Autofill and press "Register Native Messaging Host" once. Then restart the browser.'
      );
  }
}

async function showSettings(host) {
  const settings = await send({ type: 'PASSNEST_SETTINGS' });
  if (!settings) return;
  $('offerSave').checked = settings.offerSave;
  $('passkeys').checked = settings.passkeys;
  const row = $('neverRow');
  row.hidden = !host || !settings.neverSave.includes(host);
  $('askAgain').onclick = async () => {
    await send({
      type: 'PASSNEST_SETTINGS',
      change: { neverSave: settings.neverSave.filter((item) => item !== host) },
    });
    row.hidden = true;
  };
}

for (const name of ['offerSave', 'passkeys']) {
  $(name).addEventListener('change', (e) =>
    send({ type: 'PASSNEST_SETTINGS', change: { [name]: e.target.checked } })
  );
}
$('newPassword').addEventListener('click', async () => {
  clearFeedback();
  showAnswer(await send({ type: 'PASSNEST_COMMAND_ACTIVE_TAB', command: 'generate-password' }), 'Done.');
});
$('lockBtn').addEventListener('click', async () => {
  await send({ type: 'PASSNEST_LOCK' });
  loadState();
});
$('refreshBtn').addEventListener('click', () => {
  $('search').value = '';
  loadState();
});
loadState();
