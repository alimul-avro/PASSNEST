/**
 * PASSNEST — the boxes that the extension shows inside a page.
 *
 * They live in closed shadow roots and in the top layer of the browser. A
 * click only counts when it comes from the person and the box is really what
 * they see, so that a page can't trick them into clicking it.
 */
(function () {
  if (globalThis.PassnestUi) return;

  const STYLE = `
    :host { all: initial; }
    * { box-sizing: border-box; }
    .box { width: 300px; background: #131C26; color: #F1F5F9; border: 1px solid #263445;
      border-radius: 10px; box-shadow: 0 10px 28px rgba(0,0,0,.42); overflow: hidden;
      font: 12.5px/1.45 system-ui, -apple-system, "Segoe UI", sans-serif; }
    .head { display: flex; align-items: center; justify-content: space-between; padding: 8px 10px;
      background: #0F1E2E; border-bottom: 1px solid #263445; font-size: 11px; font-weight: 700;
      letter-spacing: .4px; color: #5EEAD4; }
    .head span { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .close { background: none; border: 0; color: #94A3B8; cursor: pointer; font-size: 15px; padding: 0 4px; }
    .item { display: block; width: 100%; text-align: left; background: none; border: 0;
      border-bottom: 1px solid #1B2735; color: #F1F5F9; padding: 9px 10px; cursor: pointer; font: inherit; }
    .item:hover, .item:focus { background: #1B2735; outline: none; }
    .title { font-weight: 600; }
    .sub { font-size: 11px; color: #94A3B8; word-break: break-all; }
    .list { max-height: 260px; overflow-y: auto; }
    .msg { padding: 10px; color: #CBD5E1; word-break: break-word; }
    .warn { padding: 7px 10px; color: #FBBF24; font-size: 11px; border-bottom: 1px solid #1B2735; }
    .row { display: flex; flex-wrap: wrap; gap: 6px; padding: 0 10px 10px; }
    .btn { background: #1B2735; color: #F1F5F9; border: 1px solid #263445; border-radius: 6px;
      padding: 6px 10px; font: 600 11.5px system-ui, "Segoe UI", sans-serif; cursor: pointer; }
    .btn.main { background: #26A69A; color: #06231F; border-color: #26A69A; }
  `;

  function el(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    if (tag === 'button') node.type = 'button';
    return node;
  }

  function looksNormal(node) {
    const style = getComputedStyle(node);
    return (
      Number(style.opacity) === 1 &&
      style.visibility === 'visible' &&
      style.filter === 'none' &&
      style.clipPath === 'none' &&
      style.mixBlendMode === 'normal'
    );
  }

  /** Whether the person really clicked what they see. */
  function isRealClick(event, host) {
    if (!event.isTrusted) return false;
    if (!looksNormal(host) || !looksNormal(document.documentElement)) return false;
    if (document.body && !looksNormal(document.body)) return false;
    if (event.detail === 0 && event.type === 'click') return true; // keyboard
    if (document.elementFromPoint(event.clientX, event.clientY) !== host) return false;
    for (const other of document.querySelectorAll(':popover-open')) {
      if (other === host) continue;
      const r = other.getBoundingClientRect();
      const inside =
        event.clientX >= r.left && event.clientX <= r.right &&
        event.clientY >= r.top && event.clientY <= r.bottom;
      if (inside) return false;
    }
    return true;
  }

  /**
   * Shows a box. `place` has left and top, or is null for the upper right
   * corner. `build(box, onClick)` fills it. Returns { host, close }.
   */
  function show(title, place, build, onClose) {
    const host = document.createElement('div');
    host.style.cssText =
      'all:initial;position:fixed;margin:0;padding:0;border:0;background:transparent;' +
      'overflow:visible;z-index:2147483647;inset:auto;' +
      (place ? `left:${place.left}px;top:${place.top}px;` : 'right:16px;top:16px;');
    const shadow = host.attachShadow({ mode: 'closed' });
    const style = el('style', '', STYLE);
    const box = el('div', 'box');
    shadow.append(style, box);

    let open = true;
    function close() {
      if (!open) return;
      open = false;
      host.remove();
      if (onClose) onClose();
    }
    function onClick(button, action) {
      // Keeps the focus in the field of the page.
      button.addEventListener('mousedown', (e) => e.preventDefault());
      button.addEventListener('click', (e) => {
        e.preventDefault();
        e.stopPropagation();
        if (isRealClick(e, host)) action();
      });
    }

    const head = el('div', 'head');
    const cross = el('button', 'close', '×');
    cross.setAttribute('aria-label', 'Close');
    onClick(cross, close);
    head.append(el('span', '', title), cross);
    box.append(head);
    build(box, onClick);

    document.documentElement.appendChild(host);
    if (typeof host.showPopover === 'function') {
      host.popover = 'manual';
      try {
        host.showPopover();
      } catch (_) {
        host.removeAttribute('popover');
      }
    }
    return { host, close };
  }

  /** Asks a question. Gives the index of the button, or -1 when closed. */
  function ask(title, message, buttons) {
    return new Promise((resolve) => {
      let answer = -1;
      const shown = show(
        title,
        null,
        (box, onClick) => {
          box.append(el('div', 'msg', message));
          const row = el('div', 'row');
          buttons.forEach((label, index) => {
            const button = el('button', index === 0 ? 'btn main' : 'btn', label);
            onClick(button, () => {
              answer = index;
              shown.close();
            });
            row.append(button);
          });
          box.append(row);
        },
        () => resolve(answer)
      );
    });
  }

  function notice(message) {
    const shown = show('PASSNEST', null, (box) => box.append(el('div', 'msg', message)));
    setTimeout(shown.close, 3200);
  }

  globalThis.PassnestUi = { show, ask, notice, el };
})();
