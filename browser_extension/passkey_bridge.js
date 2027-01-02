/**
 * PASSNEST — carries passkey requests from the page to the extension.
 */
(function () {
  const api = chrome; // Firefox has it too
  const running = new Map();

  const send = (payload) =>
    new Promise((resolve) => {
      try {
        api.runtime.sendMessage(payload, (answer) => {
          void api.runtime.lastError;
          resolve(answer || { ok: false });
        });
      } catch (_) {
        resolve({ ok: false });
      }
    });

  const pause = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

  async function waitForUnlock(state) {
    const choice = await globalThis.PassnestUi.ask(
      'PASSNEST',
      `Your vault is locked. Unlock it to use a passkey for ${location.hostname}?`,
      ['Unlock PASSNEST', 'Use something else']
    );
    if (choice !== 0) return false;
    await send({ type: 'PASSNEST_FOCUS_APP' });
    for (let i = 0; i < 60 && !state.cancelled; i++) {
      await pause(2000);
      const status = await send({ type: 'PASSNEST_PING' });
      if (status.status === 'unlocked') return true;
      if (!status.ok) return false;
    }
    return false;
  }

  async function handle(kind, options, state) {
    const start = () => send({ type: 'PASSNEST_PASSKEY_START', kind, options });
    let answer = await start();
    if (answer.status === 'locked') {
      if (!(await waitForUnlock(state))) return { ok: false, status: 'elsewhere' };
      answer = await start();
    }
    while (answer.ok && answer.status === 'waiting') {
      state.requestId = answer.requestId;
      if (state.cancelled) {
        send({ type: 'PASSNEST_PASSKEY_CANCEL', requestId: state.requestId });
        return { ok: false };
      }
      await pause(1000);
      answer = await send({ type: 'PASSNEST_PASSKEY_RESULT', requestId: state.requestId });
    }
    return answer;
  }

  window.addEventListener('message', async (event) => {
    const data = event.data;
    if (event.source !== window || !data || typeof data.id !== 'string') return;
    if (data.passnest === 'cancel') {
      const state = running.get(data.id);
      if (state) state.cancelled = true;
      return;
    }
    if (data.passnest !== 'ask' || (data.kind !== 'create' && data.kind !== 'get')) return;
    const state = { cancelled: false };
    running.set(data.id, state);
    const response = await handle(data.kind, data.options, state);
    running.delete(data.id);
    window.postMessage({ passnest: 'answer', id: data.id, response }, window.location.origin);
  });
})();
