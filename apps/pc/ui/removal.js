/* A program the player removed waits before it leaves the library, as on the Mac (UndoOffers, UndoNotice): a notice counts the
   seconds, and Undo keeps it until then. The core writes nothing before `programs.left`, so an Oort that stops loses nothing.
   One at a time, and it ends once: at zero, or when the app calls `finish` (another removal, another profile, Quit, Restart). */
import { fill, h } from './gen/pieces.js';

const TICK = 100;

/* covered: the notice cannot be seen now; pointing: the mouse is in hand; ways: the ways back in words, then the badge and the
   word of the one that is held or pressed; gave: the focus goes back to the screen; marked, gone and failed: what the library
   shows after each. */
export const removal = ({ el, status, t, ask, key, covered, pointing, ways, gave, marked, gone, failed }) => {
  let waiting = null, busy = null, over = false, timer = 0;
  const name = h('b'), detail = h('span'), seconds = h('span', { cls: 'left num', 'aria-hidden': 'true' }), badge = h('span', { cls: 'badge' }), how = h('span');
  const undoKey = key(' ', () => undo(), { id: 'undo' }), hint = h('p', { cls: 'how', 'aria-hidden': 'true' }, badge, how), level = h('i', { style: `transition-duration:${TICK}ms` });
  undoKey.setAttribute('aria-describedby', 'leaving-words');
  fill(el, h('div', { cls: 'line' }, h('p', { cls: 'words', id: 'leaving-words' }, name, detail), seconds, undoKey), hint, h('div', { cls: 'drain', 'aria-hidden': 'true' }, level));
  // Pressed with the mouse, it takes no focus from the screen; a finger that rests on it is not a pointer over it.
  el.addEventListener('mousedown', e => e.preventDefault());
  el.addEventListener('pointerenter', e => { over = e.pointerType !== 'touch'; tick(); });
  el.addEventListener('pointerleave', () => { over = false; tick(); });

  const shown = () => !!waiting && !el.hidden, focused = () => shown() && el.contains(document.activeElement);
  const left = () => waiting.since == null ? waiting.left : Math.max(0, waiting.left - (performance.now() - waiting.since) / 1000);
  /* 10 until a second has gone, then 9, and 1 in the last second. */
  const whole = () => Math.ceil(left());
  const say = (e, text) => { if (e.textContent !== text) e.textContent = text; };
  const tick = () => {
    if (!waiting) return;
    el.hidden = covered();
    // Nothing leaves before the player can see the time left, nor while they are on the notice. A mouse left there
    // while they use a controller or the keys does not count.
    const here = !el.hidden && (over && pointing() || focused()), still = el.hidden || here;
    if (still !== (waiting.since == null)) { waiting.left = left(); waiting.since = still ? null : performance.now(); }
    const [words, mark, way] = ways();
    say(name, t('%@ leaves your library', waiting.name)); say(detail, here ? t('Paused while you are on this notice.') : words);
    say(seconds, t('%@ s', whole())); say(undoKey.firstElementChild, t('Undo')); say(badge, mark ?? ''); say(how, way ?? '');
    hint.hidden = !mark || focused();
    level.style.transform = `scaleX(${left() / waiting.total})`;
    if (!still && left() <= 0) finish();
  };
  const end = () => {
    const was = waiting, inside = focused();
    waiting = null; over = false; clearInterval(timer); el.hidden = true; status.textContent = '';
    if (inside) gave();
    return was;
  };
  /* True once nothing waits any more; false when it could not be written, and the program stays. */
  const finish = () => {
    if (!waiting) return busy ?? Promise.resolve(true);
    const game = end();
    return busy = ask('programs.left').then(left => {
      // A core that started again meanwhile forgot it: nothing was removed.
      if (!left) throw 'core-lost';
      return true;
    }).catch(e => { failed(game, e); return false; }).then(async done => { await gone(game, done); return done; }).finally(() => { busy = null; });
  };
  const undo = () => {
    if (!waiting) return false;
    const game = end();
    ask('programs.stay').catch(() => {});
    marked(game);
    return true;
  };
  return {
    shown, focused, finish, undo, tick,
    is: id => waiting?.id === id,
    get now() { return waiting && { name: waiting.name, seconds: whole() }; },
    focus: () => { undoKey.focus({ preventScroll: true }); tick(); },
    leave: () => { gave(); tick(); },
    start: async (game, program) => {
      if (waiting?.id === game.id) return;
      await finish();
      let total;
      try { total = (await ask('programs.leave', { key: program })).seconds; } catch (e) { return failed(game, e); }
      if (!total) return gone(game, true);
      waiting = { id: game.id, name: game.name, total, left: total, since: performance.now() };
      timer = setInterval(tick, TICK);
      // Said once, not every second.
      status.textContent = [t('%@ leaves your library', game.name), t('%@ s', total), ways()[0]].join('. ');
      tick(); marked(game);
    },
  };
};
