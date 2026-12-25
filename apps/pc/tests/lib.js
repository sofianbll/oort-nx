/* Helpers for a script run inside the real window. */
(() => {
  // No controller but the script's own: one at hand on the machine must not press anything.
  window.PAD = null; navigator.getGamepads = () => window.PAD ? [window.PAD] : [];
  const wait = ms => new Promise(r => setTimeout(r, ms));
  const T = () => window.__TAURI__.core;
  // Driven from outside (tests/windows/drive.mjs), what the page cannot do is asked there; on a Mac, of the debug build.
  let asked = 0; const replies = new Map(); window.hostReply = (id, v) => { replies.get(id)?.(v); replies.delete(id); };
  const host = (command, ...args) => new Promise(r => { const id = ++asked; replies.set(id, r); window.oortHost(JSON.stringify({ id, command, args })); });
  const report = line => window.oortHost ? host('report', line) : T().invoke('report', { line });
  const picture = name => window.oortHost ? host('shot', name) : T().invoke('shot', { path: `${window.OUT}/${window.TAG}${name}.tiff` });
  const P = window.P = {
    wait, host, fails: 0,
    say: (...a) => report(a.map(x => typeof x === 'string' ? x : JSON.stringify(x)).join(' ')),
    async shot(name) { await wait(500); await picture(name); },
    async until(f, ms = 8000, what = '') { const t0 = performance.now(); for (;;) { let v; try { v = await f(); } catch { } if (v) return v; if (performance.now() - t0 > ms) throw new Error('never: ' + (what || f)); await wait(40); } },
    ok(v, what) { if (!v) { P.fails++; P.say('FAIL', what); } else P.say('ok', what); },
    same(a, b, what) { P.ok(JSON.stringify(a) === JSON.stringify(b), `${what}: ${JSON.stringify(a)}${JSON.stringify(a) === JSON.stringify(b) ? '' : ' instead of ' + JSON.stringify(b)}`); },
    async key(k, o = {}) { (document.activeElement || document.body).dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true, ...o })); await wait(90); },
    async press(name, n = 1) { for (let i = 0; i < n; i++) { window.oort.act(name); await wait(110); } },
    pad(id = 'Xbox Controller (STANDARD GAMEPAD)') { window.PAD = { id, mapping: 'standard', connected: true, timestamp: 1, buttons: Array.from({ length: 17 }, () => ({ pressed: false, value: 0 })), axes: [0, 0, 0, 0] }; },
    async foreground() {
      await P.say('controller sample before foreground', { visible: !document.hidden, focused: document.hasFocus() });
      if (window.oortHost && !document.hasFocus()) await host('front');
      await P.until(() => !document.hidden && document.hasFocus(), 4000, 'foreground for controller polling');
    },
    /* The page reads the controller once a frame: on a busy computer, a press shorter than two frames would never be seen. */
    read: () => Promise.race([new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r))), wait(1000)]),
    async button(i, ms = 70) { if (window.oortHost && !document.hasFocus()) { await host('front'); await wait(300); } window.PAD.buttons[i].pressed = true; await wait(ms); await P.read(); window.PAD.buttons[i].pressed = false; await wait(120); await P.read(); },
    /* The middle of something on the page; a real mouse or finger there (through the debugging port only). */
    at: (s, dx = 0) => { const e = typeof s === 'string' ? document.querySelector(s) : s, r = e.getBoundingClientRect(); return [r.left + r.width / 2 + dx, r.top + r.height / 2]; },
    /* Settings, as a keyboard opens them. */
    async settings() { await P.key(',', { ctrlKey: true }); await P.until(() => document.querySelector('.shell'), 5000, 'Settings'); },
    async integrations() {
      await P.settings();
      document.querySelector('.side [data-id="c-integrations"]').click();
      const entry = document.querySelector('.list [data-id="all-integrations"]');
      entry.focus(); entry.click();
      return P.until(() => document.querySelector('[data-screen="integrations"]:not([hidden])'), 5000, 'Integrations');
    },
    text: s => document.querySelector(s)?.textContent.trim() ?? null,
    focus: () => document.activeElement?.textContent.trim().replace(/\s+/g, ' ').slice(0, 60),
    id: () => document.activeElement?.dataset.id ?? null,
    covered(control, what) {
      P.ok(control?.isConnected && control.closest('.layer')?.inert, `${what}: the covered layer is inert`);
      const focused = document.activeElement;
      control?.focus();
      P.ok(document.activeElement === focused && focused !== control, `${what}: covered control cannot take focus`);
    },
    alert(dialog, behind, first, what) {
      P.same(dialog.getAttribute('aria-modal'), 'true', `${what}: modal alert`);
      P.same(dialog.getAttribute('aria-label'), dialog.querySelector('h1')?.textContent, `${what}: titled alert`);
      const reason = document.getElementById(dialog.getAttribute('aria-describedby'));
      P.ok(dialog.contains(reason) && reason.textContent.trim(), `${what}: linked reason`);
      P.ok(dialog.contains(document.activeElement), `${what}: focus is inside the alert`);
      P.same(P.focus(), first, `${what}: safe action focused first`);
      P.covered(behind, what);
    },
    /* A short question of three answers at most, as the Mac's: centred, its keys side by side, its hints on the card, all of it in the window. */
    question(dialog, labels, focus, back, what) {
      const keys = [...dialog.querySelectorAll('.keys .key')], box = e => e.getBoundingClientRect(), card = box(dialog.firstElementChild);
      const middle = r => (r.left + r.right) / 2, near = (a, b, by = 1.5) => Math.abs(a - b) <= by;
      P.same(keys.map(k => k.textContent), labels, `${what}: the answers, from left to right`);
      P.same(P.focus(), focus, `${what}: the answer chosen first`);
      P.ok(!document.activeElement.classList.contains('danger'), `${what}: never one that loses something`);
      P.ok(keys.every((k, i) => !i || near(box(k).top, box(keys[0]).top) && box(k).left > box(keys[i - 1]).right), `${what}: side by side`);
      P.ok(keys.every(k => k.scrollWidth <= k.clientWidth && box(k).left >= card.left && box(k).right <= card.right), `${what}: no answer is cut`);
      P.ok(near(middle(card), innerWidth / 2) && near((card.top + card.bottom) / 2, innerHeight / 2), `${what}: the card is in the middle`);
      P.same([...dialog.querySelectorAll('h1,p')].map(e => getComputedStyle(e).textAlign), [...dialog.querySelectorAll('h1,p')].map(() => 'center'), `${what}: centred words`);
      const hints = [...dialog.querySelectorAll('.screen-dialog-hints .hint')];
      P.ok(hints.length === 2 && !document.querySelector('#hints .hint'), `${what}: Back and Select on the card, nowhere else`);
      P.same(hints[0]?.lastElementChild.textContent, back, `${what}: B says the way back`);
      P.ok(hints.every(e => box(e).top >= box(keys.at(-1)).bottom && box(e).bottom <= card.bottom), `${what}: the hints are under the keys`);
      P.ok(card.top >= 0 && card.bottom <= innerHeight && card.left >= 0 && card.right <= innerWidth, `${what}: all of it is in the window`);
    },
    /* What the row of numbers says. */
    stats: where => [...document.querySelectorAll(`${where} .stats > div`)].map(e => [e.querySelector('dt').textContent, e.querySelector('dd').textContent]),
    statusRegion(status, what) {
      P.ok(status === document.querySelector('#card-status') && status?.matches('[role=status][aria-atomic=true]') &&
        status.getClientRects().length && getComputedStyle(status).visibility === 'visible' &&
        !status.closest('[hidden],[inert],[aria-hidden=true]'), `${what}: persistent status is exposed`);
    },
    cardStatus(status, phrase) {
      P.statusRegion(status, phrase);
      const card = document.querySelector('#card.on');
      P.ok(status?.textContent.includes(phrase), `${phrase}: status text`);
      P.same(status?.textContent, [...(card?.children || [])].map(line => line.textContent).join(' '), `${phrase}: all card text announced`);
      P.ok(card?.matches('[aria-hidden=true]:not([role=status],[aria-live])'), `${phrase}: visual card does not announce twice`);
    },
    /* The texts of the page in front that a player cannot read whole: cut by their box in width or height, out of the
       window, over another text, or under the bar of hints with nothing left to scroll. The names of games are theirs. */
    cut() {
      const EDGE = 1.5, bad = new Set(), games = new Set(window.oort.library.games.map(g => g.name)), bar = document.querySelector('#hints');
      const texts = (root, seen = []) => {
        const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT), range = document.createRange();
        for (let node; (node = walker.nextNode());) {
          const el = node.parentElement, text = node.textContent.trim();
          if (!text || games.has(text) || el.closest('.icon,.sr,#card-status') || !el.checkVisibility({ opacityProperty: true, visibilityProperty: true })) continue;
          range.selectNodeContents(node);
          const rects = [...range.getClientRects()].filter(r => r.width); if (rects.length) seen.push({ el, text, rects });
        }
        return seen;
      };
      const shown = new Map(), say = (what, text) => bad.add(`${what}: ${text.slice(0, 40)}`);
      // The height of a line holds more than its letters: a third of it may leave the box.
      const PANELS = '.dialog>div,.panel,.screen-box,.sheet,.col,.steps,.info,.find,.empty,.detail>.in';
      const outside = (r, box, wide = true, high = true) => wide && (r.left < box.left - EDGE || r.right > box.right + EDGE) || high && (r.top < box.top - r.height / 3 || r.bottom > box.bottom + r.height / 3);
      const layers = [...document.querySelectorAll('.layer:not([hidden]):not([inert])')], card = document.querySelector('#card.on'), hints = texts(bar), page = layers.flatMap(l => texts(l));
      const top = Math.min(innerHeight, ...hints.flatMap(t => t.rects.map(r => r.top)));
      for (const { el, text, rects } of [...page, ...hints, ...card ? texts(card) : []]) {
        const own = el.closest('.key,.row,.chip,.hint,.tabs button,.side button,.badge');
        if (own && rects.some(r => outside(r, own.getBoundingClientRect()))) say('out of its button', text);
        const panel = el.closest(PANELS);
        let wide = true, high = true, left = 0, seen = rects;
        for (let box = el; box && box !== document.body; box = box.parentElement) {
          const style = getComputedStyle(box), scrolls = v => v === 'auto' || v === 'scroll';
          if (scrolls(style.overflowX)) wide = false;
          if (box === panel && wide && rects.some(r => outside(r, box.getBoundingClientRect(), true, false))) say('out of its panel', text);
          if (high && scrolls(style.overflowY)) { high = false; left = box.scrollHeight - box.clientHeight - box.scrollTop; }
          if (style.overflowY !== 'visible') { const b = box.getBoundingClientRect(); seen = seen.map(r => ({ left: Math.max(r.left, b.left), right: Math.min(r.right, b.right), top: Math.max(r.top, b.top), bottom: Math.min(r.bottom, b.bottom), height: r.height })); }
          if ((style.overflowX !== 'visible' || style.overflowY !== 'visible') && rects.some(r => outside(r, box.getBoundingClientRect(), wide && style.overflowX !== 'visible', high && style.overflowY !== 'visible'))) say('cut', text);
        }
        // A longer translation would be cut: only what scrolls sideways may stay on one line.
        if (wide && el.closest('.key,.row,.chip,.hint') && !el.closest('.badge') && getComputedStyle(el).whiteSpace === 'nowrap') say('cannot wrap', text);
        if (rects.some(r => outside(r, { left: 0, top: 0, right: innerWidth, bottom: innerHeight }, wide, high))) say('out of the window', text);
        if (hints.length && !el.closest('#hints,#card') && rects.some(r => r.bottom - left > top + r.height / 3)) say('under the hints', text);
        shown.set(el, seen);
      }
      const over = (a, b) => Math.min(a.right, b.right) - Math.max(a.left, b.left) > 3 && Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > Math.min(a.height, b.height) / 3;
      for (const list of [page.filter(t => !t.el.closest('.shelf,.grid')), hints]) for (let i = 0; i < list.length; i++) for (let k = i + 1; k < list.length; k++)
        if (list[i].el !== list[k].el && shown.get(list[i].el).some(a => shown.get(list[k].el).some(b => over(a, b)))) say('over another', `${list[i].text.slice(0, 18)} / ${list[k].text}`);
      return [...bad];
    },
    /* A program of the fixtures, by its path; a folder of the disk, through the app's own picker. */
    program: path => path + (window.SYSTEM === 'windows' ? '.exe' : ''),
    rows: () => [...document.querySelectorAll('.sheet .row')],
    async browse(path) {
      // On Windows the picker starts with the drives.
      if (window.SYSTEM !== 'windows') { await P.until(() => document.querySelector('.sheet [data-id=up]')); await P.press('b'); }
      const parts = path.split('/');
      for (const [i, part] of (window.SYSTEM === 'windows' ? parts.entries() : [[parts.length - 1, parts.at(-1)]])) {
        const want = i ? part : part + '\\', row = () => P.rows().find(r => r.querySelector('.what').firstChild.textContent === want);
        await P.until(row, 8000, 'the folder ' + want); row().click();
      }
    },
    async end() { await P.say('END', P.fails, 'failures'); await wait(100); T().invoke('quit'); },
  };
  window.addEventListener('error', e => { P.fails++; P.say('ERROR', e.message, e.filename + ':' + e.lineno); });
  window.addEventListener('unhandledrejection', e => { P.fails++; P.say('REJECTED', String(e.reason), e.reason?.stack || ''); });
  // A hand on the machine while a script runs is told apart from a fault.
  for (const kind of ['keydown', 'pointerdown']) addEventListener(kind, e => { if (e.isTrusted && !window.oortHost) P.say('HAND', kind, e.key || e.target?.className || ''); }, true);
  window.probe = f => addEventListener('DOMContentLoaded', async () => { try { await P.until(() => document.documentElement.dataset.ready, 15000, 'ready'); if (!window.GUIDE && document.querySelector('.steps')) { document.querySelector('[data-id=skip]').click(); await P.until(() => !document.querySelector('.steps'), 5000, 'the first steps can be skipped'); } await f(P); } catch (e) { P.fails++; await P.say('THROWN', String(e && e.message || e), window.oort && oort.layers.map(l => l.el.className + ':' + l.el.textContent.slice(0, 60)), document.activeElement && document.activeElement.outerHTML.slice(0, 160)); await P.shot('thrown').catch(() => {}); } await P.end(); });
})();
