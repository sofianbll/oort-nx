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
    /* Oort has the front since the script began. Lost, it is a failure that names who has it; the front is then taken
       back so that the rest of the script still tells something. */
    async foreground(what = 'controller polling') {
      if (window.oortHost && !document.hasFocus()) {
        P.ok(false, `Oort keeps the front, for ${what}: ${(await host('state'))?.frontTitle || 'another window'} has it`);
        await host('front');
      }
      await P.until(() => !document.hidden && document.hasFocus(), 4000, 'foreground for ' + what);
    },
    async button(i, ms = 70) { if (window.oortHost) await P.foreground('controller button ' + i); window.PAD.buttons[i].pressed = true; await wait(ms); window.PAD.buttons[i].pressed = false; await wait(120); },
    /* The invented games created after `asked`, from their own times (tests/windows/FakeGame.cs); `left` is not a number
       for one that did not leave. */
    games(trace, asked) {
      const marks = trace.split(/\r?\n/).map(l => /^(\S+) game pid=(\d+) (.*)$/.exec(l)).filter(Boolean);
      return marks.map(m => ({ pid: m[2], created: Date.parse(/created=(\S+)/.exec(m[3])?.[1]) })).filter(g => g.created >= asked)
        // Windows gives a number again once its process is gone: an end before this start is another game's.
        .map(g => ({ ...g, left: Date.parse(marks.find(m => m[2] === g.pid && m[3] === 'leaving' && Date.parse(m[1]) >= g.created)?.[1]) }));
    },
    /* The first of them, until it left. */
    life(trace, asked) {
      const [game] = P.games(trace, asked);
      if (!game?.left) return { why: game ? 'the game did not leave' : 'no game came after the request' };
      return { created: game.created, life: (game.left - game.created) / 1000, wait: (game.created - asked) / 1000 };
    },
    /* A session of several programs, a stub then its game, is over when the last of them left: not before, and within a
       second (0.4 s measured on a slow ARM64 runner). How long they lived is theirs, not Oort's. */
    followed(trace, asked, ended, programs) {
      const games = P.games(trace, asked), left = Math.max(...games.map(g => g.left)), tenth = ms => Math.round(ms / 100) / 10;
      return { ok: games.length === programs && ended - left >= -100 && ended - left <= 1000, programs: games.length, life: tenth(left - games[0]?.created), late: tenth(ended - left) };
    },
    /* Oort's count of a game it started itself, against that life. A slow machine makes a game live longer: that is its
       time too. Oort counts whole seconds and waits for the process to be gone, a little after the game said it left. */
    counted(trace, asked, seconds) {
      const { why, life, wait } = P.life(trace, asked);
      if (why) return { ok: false, why };
      return { ok: seconds >= life - 1 && seconds <= life + 2, seconds, life: Math.round(life * 10) / 10, wait: Math.round(wait * 10) / 10 };
    },
    /* The bounds of a script, then the same check. Only the installed Windows proof has the game's own times: they tell
       a wrong count from a game that lived too long, or came too late (6 s, as for Oort to step aside in windows.js). */
    async played(asked, seconds, least, most) {
      P.ok(seconds >= least && seconds <= most, `played ${seconds} s, within ${least} to ${most}`);
      if (window.SYSTEM !== 'windows' || !window.oortHost) return;
      const time = P.counted(await host('read', RUN + '/trace-play.txt') || '', asked, seconds);
      P.ok(time.ok, 'played as long as the game lived: ' + JSON.stringify(time));
      P.ok(time.life >= least && time.life <= most, `the game lived ${time.life} s, within ${least} to ${most}`);
      P.ok(time.wait <= 6, `the game came ${time.wait} s after the request, within 6`);
    },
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
