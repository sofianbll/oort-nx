/* A removed program waits before it leaves the library: what is shown, every way back, and every way it ends. Headless
   only: the clock of the countdown is moved by hand, so nothing waits ten seconds. */
probe(async P => {
  const word = (a, b) => document.documentElement.lang === 'fr' ? a : b, $ = s => document.querySelector(s);
  // The countdown reads performance.now(): stopped, then moved. Waiting for the page keeps the real time.
  let now = performance.now(); performance.now = () => now;
  P.until = async (f, ms = 8000, what = '') => { const t0 = Date.now(); for (;;) { let v; try { v = await f(); } catch { } if (v) return v; if (Date.now() - t0 > ms) throw new Error('never: ' + (what || f)); await P.wait(40); } };
  const pass = async s => { now += s * 1000; await P.wait(260); };
  // What the core is asked, in order; `refuse` is an answer the core could give.
  const core = window.__TAURI__.core, invoke = core.invoke, calls = []; let refuse = null, stays = false, slow = null;
  core.invoke = async (name, args) => {
    const what = name === 'core' ? args.method : name;
    if (/^programs\.|^profiles\.select|^quit|^restart|^launch$/.test(what)) calls.push(what);
    if (refuse?.[0] === what) { const e = refuse[1]; refuse = null; throw e; }
    if (slow && what === 'library.rescan') await slow;
    return stays && (what === 'quit' || what === 'restart') ? null : invoke(name, args);
  };
  // French puts a hard space before its colons.
  const text = s => P.text(s)?.replace(/\u00a0/g, ' ') ?? null;
  const notice = () => $('#leaving:not([hidden])'), digits = () => text('#leaving .left'), key = () => $('#leaving .key');
  const names = async () => (await oort.ask('folders')).programs.map(p => p.name);
  const find = name => oort.library.games.find(g => g.name === name), tile = name => $(`.shelf .tile[data-id="${find(name)?.id}"]`);
  const add = async name => { await oort.ask('programs.add', { program: P.program(RUN + '/programs/lb_x64'), args: name.replace(/\W/g, ''), name }); };
  const again = async () => { dispatchEvent(new Event('focus')); await P.wait(400); };
  const goTo = async name => { const g = find(name); await P.press('lt'); for (let k = 0; k <= oort.library.games.indexOf(g); k++) { oort.act('right'); await P.wait(25); } await P.wait(200); P.same(P.id(), g.id, 'on ' + name); return g; };
  const home = async () => { while (oort.layers.length > 1) { const n = oort.layers.length; oort.act('b'); await P.until(() => oort.layers.length < n || !document.activeElement.closest('.col')); } await P.wait(100); };
  const askRemove = async name => {
    await goTo(name); await P.press('menu'); (await P.until(() => $('.aside [data-id=all]'))).click(); (await P.until(() => $('.side [data-id=g-place]'))).click();
    (await P.until(() => $('.list [data-id=remove]'))).click(); await P.until(() => $('.dialog')); P.same(P.focus(), word('Annuler', 'Cancel'), 'asked first, the way back chosen');
  };
  // An answer by its word, wherever it stands.
  const answer = label => { const one = [...document.querySelectorAll('.dialog .key')].find(e => e.textContent === label); P.ok(one, 'the answer ' + label); one.click(); };
  const remove = async name => { await askRemove(name); answer(word('Retirer', 'Remove')); await P.until(() => oort.layers.length === 1, 4000, 'back in the library'); await P.wait(600); };

  await oort.ask('folders.add', { path: RUN + '/games' });
  for (const name of ['Solar Garden', 'Paper Kite', 'Tin Boat']) await add(name);
  await again(); await P.until(() => tile('Solar Garden') || find('Solar Garden'));
  // Played once, and a favorite: what Undo gives back.
  const solar = find('Solar Garden').id;
  await oort.ask('game.favorite', { id: solar, on: true });
  await oort.ask('session.end', { session: await oort.ask('session.start', { id: solar }), code: 0, closed: false }); await again(); await P.press('rt'); await P.press('lt');
  const before = JSON.stringify(oort.library.games.map(g => [g.id, g.favorite, g.last, g.seconds]));
  const same = what => P.same(JSON.stringify(oort.library.games.map(g => [g.id, g.favorite, g.last, g.seconds])) === before, true, `${what}: place, favorite and play time as before`);
  calls.length = 0;

  // What is shown.
  await remove('Solar Garden');
  P.ok(notice(), 'a notice says it leaves'); P.same(digits(), '10 s', 'ten seconds, whole');
  P.same(text('#leaving .words b'), word('Solar Garden quitte la bibliothèque', 'Solar Garden leaves your library'), 'which one');
  P.same(text('#leaving .words span'), word('Annuler : Ctrl+Z ou centre d’activité', 'Undo: Ctrl+Z or the activity center'), 'the ways back');
  P.same(text('#leaving .words span').includes('⌘'), false, 'no Mac key'); P.same(key().textContent, word('Annuler', 'Undo'), 'its key');
  P.same(await names(), ['Solar Garden', 'Paper Kite', 'Tin Boat'], 'the core still has it'); P.ok(!calls.includes('programs.left') && !calls.includes('programs.remove'), 'nothing was removed');
  P.same(P.id(), solar, 'the focus stays on the game');
  const u = Math.min(innerWidth / 1920, innerHeight / 1080), r = notice().getBoundingClientRect();
  P.ok(Math.abs(innerWidth - r.right - 64 * u) <= 1.5 && Math.abs(r.top - 112 * u) <= 1.5, `top right, where the cards are: ${[innerWidth - r.right, 64 * u, r.top, 112 * u].map(Math.round)}`); P.ok(r.left >= 0 && r.bottom < innerHeight, 'all of it in the window');
  await P.until(() => getComputedStyle(tile('Solar Garden').querySelector('.face')).opacity === '0.5', 3000, 'its tile is dimmed');
  P.same([...document.querySelectorAll('.shelf .face')].filter(e => getComputedStyle(e).opacity !== '1').length, 1, 'the others are not');
  P.same($('.info [data-id=primary]').getAttribute('aria-disabled'), 'true', 'Play is off');
  await P.key('Enter', { ctrlKey: true }); $('.info [data-id=primary]').click(); tile('Solar Garden').click(); await P.wait(200);
  P.ok(!calls.includes('launch') && oort.layers.length === 1, 'and refused, however it is asked');
  const status = $('#leaving-status'), said = status.textContent;
  P.ok(status.matches('[role=status][aria-atomic=true]') && said.includes('Solar Garden') && said.includes('10 s') && said.includes('Ctrl+Z'), 'said once: ' + said);
  P.ok(!notice().matches('[aria-live],[role=status]') && $('#leaving .left').getAttribute('aria-hidden') === 'true', 'the seconds are not read one by one');
  P.same(P.stats('.info').length > 1, true, 'its numbers stay');
  await P.shot('80-leaving-10');
  const bar = () => new DOMMatrix(getComputedStyle($('#leaving .drain i')).transform).a;
  await pass(7); P.same(digits(), '3 s', 'seven seconds later'); await P.until(() => Math.abs(bar() - .3) < .02, 4000, 'the bar at three tenths'); P.ok(true, 'the bar empties with the time'); P.same(status.textContent, said, 'nothing more is said');
  await P.shot('81-leaving-3');

  // Every way back, and nothing left of it after.
  const back = async (how, run) => {
    if (!notice()) await remove('Solar Garden');
    await run(); await P.until(() => !notice(), 3000, how); await pass(30);
    P.same(await names(), ['Solar Garden', 'Paper Kite', 'Tin Boat'], how + ': still there after its time'); same(how); P.same(P.id(), solar, how + ': the same focus');
    await P.until(() => getComputedStyle(tile('Solar Garden').querySelector('.face')).opacity === '1', 3000, how + ': not dimmed'); P.same($('.info [data-id=primary]').getAttribute('aria-disabled'), null, how + ': Play is back');
  };
  await back('Ctrl+Z', () => P.key('z', { ctrlKey: true }));
  await back('a click', async () => key().click());
  await back('the activity center', async () => { await P.press('home'); (await P.until(() => $('.orb[data-id=activity]'))).click(); const line = await P.until(() => $('.sheet [data-id=leaving]')); P.ok(line.textContent.includes('Solar Garden'), 'a line of its own in the activity center'); await P.until(() => document.activeElement === line); await P.wait(150); P.ok(P.text('#hints').includes(word('Annuler', 'Undo')), 'and the hint says what it does: ' + P.text('#hints')); await P.shot('82-activity'); line.click(); await P.until(() => !$('.sheet [data-id=leaving]')); await home(); });
  // The first press may only make the controller known.
  P.pad(); await P.foreground(); await P.until(async () => { await P.button(15); return document.documentElement.dataset.hand === 'pad'; }, 8000, 'the controller is in use');
  await back('X held', async () => {
    P.same(text('#leaving .words span'), word('Annuler : centre d’activité', 'Undo: Activity center'), 'with a controller, no key of a keyboard'); P.ok(text('#leaving .how').includes(word('Maintenir', 'Hold')), 'and what to hold');
    await P.shot('83-leaving-pad');
    await P.button(2); await P.until(() => $('.detail'), 3000, 'X, short, still opens the page'); P.ok(notice(), 'the notice is there too'); P.same($('.detail [data-id=primary]').getAttribute('aria-disabled'), 'true', 'Play is off on its page');
    await P.press('b'); await P.until(() => oort.layers.length === 1); await P.wait(300); await P.button(2, 700); P.same(oort.layers.length, 1, 'held, X opens nothing');
  });
  // A real mouse, put down where the notice comes: it counts once it is the thing in hand.
  const paused = word('En pause tant que tu es sur l’avis.', 'Paused while you are on this notice.'), hand = () => document.documentElement.dataset.hand;
  const spot = [innerWidth - 200 * u, 150 * u], point = async (x, y) => { await P.host('move', x - 30, y); await P.host('move', x, y); await P.until(() => hand() === 'mouse', 3000, 'the mouse is in hand'); await P.wait(260); };
  await point(...spot); await P.button(15); P.same(hand(), 'pad', 'the controller again'); await remove('Solar Garden');
  P.ok(notice().matches(':hover'), 'the notice comes under the still mouse'); await pass(2); P.same([digits(), text('#leaving .words span').includes(paused)], ['8 s', false], 'with a controller, a still mouse does not stop the time');
  await point(...spot); await pass(40); P.same([digits(), text('#leaving .words span')], ['8 s', paused], 'moved over it: paused');
  await P.key('ArrowLeft'); await P.wait(260); await pass(1); P.same([hand(), digits()], ['keys', '7 s'], 'with the keyboard, on again');
  await P.key('z', { ctrlKey: true }); await P.until(() => !notice()); await point(40, innerHeight / 2);
  window.PAD = null; await P.wait(400); await P.key('ArrowLeft'); await P.key('ArrowRight');

  // Another game or key chosen meanwhile: to the notice and back, the player is where they were.
  // A game whose tile is drawn together with the one that leaves: the shelf only draws the tiles near the one chosen.
  const near = 'Amber Station', other = find(near).id, chosen = () => [P.id(), P.text('.info h1')], there = async what => { await P.key('Tab'); P.ok(document.activeElement === key(), what + ': on Undo'); await P.key('Escape'); };
  await remove('Solar Garden'); await goTo(near); P.ok(tile('Solar Garden'), 'both tiles are drawn'); await there('another game'); P.same(chosen(), [other, near], 'another game: Esc goes back to it');
  await goTo(near); document.activeElement.blur(); await there('nothing chosen'); P.same(chosen(), [other, near], 'nothing chosen: Esc goes to the game shown');
  await goTo(near); $('.info [data-id=options]').focus(); await P.key('Tab'); oort.layers[0].info(true); await P.key('Escape'); P.same(chosen(), ['options', near], 'drawn again meanwhile: Esc goes back to the same key');
  await goTo(near); await P.press('x'); await P.until(() => $('.detail')); await P.wait(300); $('.detail [data-id=folder]').focus(); await there('its page'); P.same(P.id(), 'folder', 'its page: Esc goes back to the same key');
  $('.detail [data-id=folder]').focus(); await P.key('Tab'); await P.key(',', { ctrlKey: true }); await P.until(() => $('.shell')); await P.press('b'); await P.until(() => oort.layers.length === 2); await P.wait(400); P.same(P.id(), 'folder', 'Settings opened from the notice: back to the same key');
  if (document.activeElement === key()) key().blur();
  await home(); await goTo(near); await P.key('Tab'); await P.press('a'); await P.until(() => !notice()); P.same(chosen(), [other, near], 'Undo goes back to the other game');

  // Undo chosen on the page of another game, which is drawn again when the window comes back: still on Undo, and Enter undoes.
  await remove('Solar Garden'); await goTo(near); await P.press('x'); await P.until(() => $('.detail')); await P.wait(300); await P.key('Tab'); P.ok(document.activeElement === key(), 'its page: on Undo');
  const drawn = $('.detail [data-id=primary]'); await again(); await pass(1); P.same(drawn.isConnected, false, 'the window comes back: the page is drawn again'); P.same([document.activeElement === key(), digits()], [true, '10 s'], 'still on Undo, still paused');
  calls.length = 0; refuse = ['launch', 'start']; await P.host('key', 13); await P.wait(400); refuse = null; P.same([calls.includes('launch'), !!notice()], [false, false], 'Enter undoes, and starts nothing'); P.same(P.id(), 'primary', 'and goes back to the key of that page'); await home();
  // Enter kept down on Undo: it presses once, not also the game that takes the focus back.
  await remove('Solar Garden'); await goTo(near); await P.key('Tab'); P.ok(document.activeElement === key(), 'Enter held: on Undo');
  calls.length = 0; refuse = ['launch', 'start']; await P.host('held', 13, 12); await P.wait(300); refuse = null; P.same([calls.includes('launch'), !!notice()], [false, false], 'Enter held undoes, and starts nothing'); if (calls.includes('launch')) throw new Error('a game was started'); await home();

  // Undone while its options are open: Play comes back there too.
  await remove('Solar Garden'); await P.press('menu'); const play = await P.until(() => $('.aside [data-id=play]')); P.same([play.getAttribute('aria-disabled'), !!notice()], ['true', false], 'Play is off in its options');
  await P.key('z', { ctrlKey: true }); await P.wait(500); P.same($('.aside [data-id=play]').getAttribute('aria-disabled'), null, 'Ctrl+Z: Play is back in its options'); await home();

  // Undone while the disk is slow, then the window closes: its host asks for the end without waiting for the page.
  await remove('Solar Garden'); let read; slow = new Promise(r => { read = r; }); calls.length = 0; dispatchEvent(new Event('focus')); await P.wait(200);
  await P.key('z', { ctrlKey: true }); P.same(calls, ['programs.stay'], 'Undo does not wait for the disk');
  await invoke('core', { method: 'programs.left', params: {} }); slow = null; read(); await P.wait(400); P.same(await names(), ['Solar Garden', 'Paper Kite', 'Tin Boat'], 'and the window that closes takes nothing away');
  if (!find('Solar Garden')) throw new Error('Undo was lost');

  // The time stands still while the player is on it, or cannot see it.
  await remove('Solar Garden'); await pass(2); P.same(digits(), '8 s', 'before the pause');
  await P.key('Tab'); P.ok(document.activeElement === key(), 'Tab goes to Undo'); await pass(40); P.same([digits(), text('#leaving .words span')], ['8 s', paused], 'chosen: paused, and it says so'); await P.shot('84-paused');
  await P.key('Escape'); P.same(P.id(), solar, 'Esc gives the game its focus back'); P.ok(notice(), 'and undoes nothing'); await pass(1); P.same(digits(), '7 s', 'the time goes on');
  await point(...spot); await pass(40); P.same([digits(), text('#leaving .words span')], ['7 s', paused], 'under the pointer: paused');
  await point(40, innerHeight / 2); await pass(1); P.same(digits(), '6 s', 'and on again');
  await P.press('home'); await P.until(() => $('.menu')); P.ok(!notice(), 'covered by the control center: not shown'); await pass(40); await P.press('home'); await P.until(() => notice()); P.same(digits(), '6 s', 'and not counted');

  // It cannot be written: the game stays, and the player is told.
  refuse = ['programs.left', 'disk']; await pass(6); await P.until(() => !notice());
  await P.until(() => $('#card.on'), 3000, 'a message'); P.ok(text('#card-status').startsWith(word('Solar Garden est toujours dans ta bibliothèque.', 'Solar Garden is still in your library.')), 'it says which one, and why: ' + $('#card-status').textContent); await P.shot('85-refused');
  P.same(await names(), ['Solar Garden', 'Paper Kite', 'Tin Boat'], 'refused: still there'); same('refused'); await P.until(() => getComputedStyle(tile('Solar Garden').querySelector('.face')).opacity === '1');

  // Another one removed: the first leaves at once. Then the time runs out: once.
  await remove('Solar Garden'); calls.length = 0; await remove('Paper Kite');
  P.same(await names(), ['Paper Kite', 'Tin Boat'], 'the next removal ends the one before'); P.ok(notice().textContent.includes('Paper Kite'), 'and the notice is the new one’s'); P.same(digits(), '10 s', 'with its own time');
  calls.length = 0; await pass(10); await P.until(() => !notice()); await pass(30); P.same(calls.filter(c => c === 'programs.left').length, 1, 'removed once'); P.same(await names(), ['Tin Boat'], 'gone when its time is up');
  P.ok(!find('Paper Kite') && document.activeElement.matches('.shelf .tile') && P.id() !== 'add', 'the tile is gone, the focus is on a game beside it');

  // Another profile, Quit, Restart: it ends first.
  const { list } = await oort.ask('profiles.add', { name: 'Two' });
  await remove('Tin Boat'); calls.length = 0; await P.press('home'); (await P.until(() => $('.orb[data-id=profile]'))).click(); (await P.until(() => $('.pills [data-id=switch]'))).click(); (await P.until(() => $(`.dialog [data-id="${list.at(-1).id}"]`))).click();
  await P.until(async () => !(await names()).length, 4000, 'another profile ends it'); P.same(calls.filter(c => c === 'programs.left').length, 1, 'once'); P.ok(!notice(), 'no notice for the next player');
  for (const [id, label] of [['quit', word('Quitter', 'Quit')], ['restart', word('Redémarrer l’app', 'Restart app')]]) {
    await add('Tin Boat'); await again(); await remove('Tin Boat'); calls.length = 0; stays = true;
    await P.press('home'); (await P.until(() => $('.orb[data-id=power]'))).click(); (await P.until(() => $(`.pills [data-id=${id}]`))).click(); await P.until(() => $('.dialog')); answer(label);
    await P.until(() => calls.includes(id)); P.same(calls, ['programs.left', id], `${id}: it leaves first, then the app`); P.same(await names(), [], id + ': gone'); stays = false; await home();
  }

  // Less motion: no bar. None: at once, as before.
  await oort.ask('settings.set', { id: 'reduceMotion', value: true }); oort.apply((await oort.ask('settings.save')).view);
  await add('Tin Boat'); await again(); await remove('Tin Boat'); P.same([getComputedStyle($('#leaving .drain')).display, digits()], ['none', '10 s'], 'less motion: the seconds, no bar'); await P.shot('86-still');
  await P.key('z', { ctrlKey: true }); await P.until(() => !notice());
  await P.settings(); $('.side [data-id="c-library"]').click(); let line = await P.until(() => $('.list [data-id=removeUndoDelay]') || ($('.list [data-id^=sub-]')?.click(), null)); line.focus(); line.scrollIntoView({ block: 'center' });
  P.ok(line.textContent.includes(word('Temps pour annuler un retrait', 'Time to undo a removal')) && line.textContent.includes('10 s'), 'the setting: ' + line.textContent); await P.shot('87-setting');
  const seen = []; for (let i = 0; i < 6; i++) { line = $('.list [data-id=removeUndoDelay]'); seen.push(line.querySelector('.chip').textContent); line.click(); await P.wait(350); }
  P.same(seen, ['10 s', '20 s', '30 s', '1 min', word('Aucun', 'None'), '5 s'], 'its values'); await oort.ask('settings.set', { id: 'removeUndoDelay', value: '0' }); oort.apply((await oort.ask('settings.save')).view); await oort.ask('settings.discard');
  while (oort.layers.length > 1) { oort.act('b'); await P.wait(250); const leave = $('.dialog .danger'); if (leave) { leave.click(); await P.wait(300); } }
  await remove('Tin Boat'); P.ok(!notice(), 'None: no notice'); P.same(await names(), [], 'None: gone at once');

  // A grid longer than the window, its last game chosen, then Undo: the library changes while the player is away. The focus
  // stays on Undo, and the game chosen stays in sight, in its ring.
  for (const [id, value] of [['removeUndoDelay', '10'], ['reduceMotion', false]]) await oort.ask('settings.set', { id, value }); oort.apply((await oort.ask('settings.save')).view);
  await add('Solar Garden'); for (let i = 10; i < 40; i++) await add('Orchard ' + i); await again(); await P.until(() => find('Orchard 39')); await remove('Solar Garden');
  await P.press('view'); await P.until(() => $('.grid')); const last = oort.library.games.at(-1); await P.press('rt'); await P.wait(900); P.same(P.id(), last.id, 'on the last game of the grid');
  const inSight = () => {
    const [t, s, r] = [`.grid .tile[data-id="${last.id}"]`, '.gridpage .scroll', '.grid .ring'].map(q => $(q).getBoundingClientRect()), mid = b => [b.left + b.width / 2, b.top + b.height / 2];
    return { seen: t.top >= s.top - 1 && t.bottom <= s.bottom + 1, ring: r.width > 20 && mid(t).every((v, i) => Math.abs(v - mid(r)[i]) < 3) };
  };
  await P.key('Tab'); P.ok($('.gridpage .scroll').scrollTop > 0 && document.activeElement === key(), 'the grid has scrolled, and Undo is chosen'); P.same(inSight(), { seen: true, ring: true }, 'the game chosen is in sight, in its ring');
  await invoke('core', { method: 'programs.add', params: { program: P.program(RUN + '/programs/lb_x64'), args: 'new', name: 'Zephyr' } }); await again(); await P.until(() => find('Zephyr')); await P.wait(600);
  P.same([document.activeElement === key(), digits()], [true, '10 s'], 'the library changed: still on Undo, still paused'); P.same(inSight(), { seen: true, ring: true }, 'the game chosen is still in sight, in its ring');
  await P.key('Escape'); await P.wait(500); P.same(P.id(), last.id, 'Esc goes back to it'); P.same(inSight(), { seen: true, ring: true }, 'and it is in sight, in its ring');
});
