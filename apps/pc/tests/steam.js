/* Games Steam installed: found on two drives, started by Steam, followed whatever Steam does first. */

/** One session as Oort counted it (`seconds`, `playing`: when it said so), against the invented game's own life in
 * trace-game.txt (tests/windows/FakeGame.cs): the first game created after `asked`, until it left. Oort looks once a
 * second (LOOK, src-tauri/src/lib.rs): it may see the game a look late and lose it a look early, then rounds. So the
 * count is the game's life to that step, never more, and nothing of the wait before the game came. */
function playTime(trace, asked, playing, seconds) {
  const look = 1, marks = trace.split(/\r?\n/).map(l => /^(\S+) game pid=(\d+) (.*)$/.exec(l)).filter(Boolean);
  const created = marks.map(m => ({ pid: m[2], at: Date.parse(/created=(\S+)/.exec(m[3])?.[1]) })).find(c => c.at >= asked);
  const left = created && marks.find(m => m[2] === created.pid && m[3] === 'leaving');
  if (!left) return { ok: false, why: created ? 'the game did not leave' : 'no game came after the request' };
  const life = (Date.parse(left[1]) - created.at) / 1000, wait = (created.at - asked) / 1000;
  const ok = playing >= created.at - 100 && seconds <= life + 0.5 && seconds >= life - 2 * look - 0.5;
  return { ok, seconds, life: Math.round(life * 10) / 10, wait: Math.round(wait * 10) / 10 };
}
probe(async P => {
  const ask = oort.ask, inv = window.__TAURI__.core.invoke, find = n => oort.library.games.find(g => g.name === n);
  const before = await ask('steam'); P.same([before.found, before.on, before.games, before.downloading, before.others, before.libraries.length], [true, false, 5, 1, 2, 2], 'what Steam has'); P.same((await ask('library')).total, 0, 'off until the player says so');
  // From the empty library.
  await P.until(() => document.querySelector('.empty [data-id=add]'), 8000, 'the empty library offers Add game'); await P.press('a'); await P.until(() => document.querySelector('.sheet [data-id=steam]'), 8000, 'Add game offers Steam'); await P.shot('70-steam'); P.same(P.id(), 'steam', 'it has the focus'); await P.press('a'); await P.until(() => oort.library.games.length === 5, 8000, 'Steam’s games come in'); await P.wait(900);
  P.same(oort.library.games.map(g => g.name).sort(), ['Glass Orchard', 'Never Comes', 'Patched Sail', 'Quiet Harbour', 'Twice Awake'], 'games, and nothing else of Steam’s');
  P.same([find('Quiet Harbour').cover, find('Quiet Harbour').hero, find('Glass Orchard').cover, find('Never Comes').cover], [true, true, true, false], 'the pictures on this computer');
  const goTo = async name => { await P.wait(500); const i = oort.library.games.indexOf(find(name)) + 1; await P.press('lt'); for (let k = 0; k < i; k++) { oort.act('right'); await P.wait(25); } await P.wait(500); P.same(P.id(), find(name).id, 'on ' + name); };
  await goTo('Quiet Harbour'); await P.shot('71-shelf'); await P.press('view'); await P.wait(400); await P.shot('72-grid'); await P.press('view'); await goTo('Never Comes'); await P.shot('73-plate');
  const ends = [], phases = [], times = []; let playing = null; const at = what => times.push(new Date().toISOString() + ' ' + what); await window.__TAURI__.event.listen('session', e => { ends.push(e.payload); at('oort session end seconds=' + e.payload.seconds); }); await window.__TAURI__.event.listen('steam', e => { phases.push(e.payload.phase); at('oort phase ' + e.payload.phase); if (e.payload.phase === 'playing') playing ??= Date.now(); });
  const back = async (what, ms = 60000) => { await P.until(() => ends.length, ms, what); await P.until(() => !oort.layers.some(l => l.launch), 8000, 'back'); await P.wait(700); };
  // One game, from the key of the page.
  // Times as Oort saw them, beside the ones the invented Steam and game write (prove.ps1 prints both).
  await goTo('Quiet Harbour'); at('probe press a'); const asked = Date.now(); await P.press('a'); await P.until(() => document.querySelector('.launch p'), 4000, 'it says that Steam was asked'); await P.shot('74-waiting'); await back('Quiet Harbour ends'); P.say('trace', times);
  const time = playTime((await P.host('read', RUN + '/Steam/trace-game.txt')) || '', asked, playing, ends[0].seconds);
  P.ok(time.ok, 'the time is the game’s, not the wait: ' + JSON.stringify(time)); P.same(ends[0].crashed, false, 'never a crash'); P.same(phases.filter((x, i) => x !== phases[i - 1]), ['waiting', 'playing'], 'waiting, then playing'); await P.shot('75-back'); P.ok(document.querySelector('#card.on'), 'the session card shows');
  // On the second drive, from its page.
  ends.length = 0; await goTo('Glass Orchard'); await P.press('x'); await P.until(() => document.querySelector('.detail')); await P.wait(400); await P.shot('76-page'); playing = null; const askedAgain = Date.now(); document.querySelector('.detail [data-id=primary]').click(); await back('Glass Orchard ends');
  const again = playTime((await P.host('read', RUN + '/Steam/trace-game.txt')) || '', askedAgain, playing, ends[0].seconds);
  P.ok(again.ok, 'followed on another drive: ' + JSON.stringify(again)); while (oort.layers.length > 1) await P.press('b');
  // Steam updates the game first.
  ends.length = 0; phases.length = 0; await goTo('Patched Sail'); await P.press('a'); await P.until(() => phases.includes('updating'), 15000, 'an update is seen'); await P.shot('77-updating'); await back('Patched Sail ends'); P.ok(ends[0].seconds >= 2 && ends[0].seconds <= 8, 'the update is not play time: ' + ends[0].seconds + ' s');
  // A game that asks Steam to start it again is one session.
  ends.length = 0; const twice = find('Twice Awake'); await inv('launch', { id: twice.id, fullscreen: false }); await back('Twice Awake ends', 90000); P.ok(ends[0].seconds >= 6 && ends[0].seconds <= 16, 'one session across the restart: ' + ends[0].seconds + ' s'); P.same((await ask('game', { id: twice.id })).sessions, 1, 'one, not two');
  // Nothing comes: the player stops waiting.
  ends.length = 0; await goTo('Never Comes'); await P.press('a'); await P.until(() => document.querySelector('.launch [data-id=close]'), 9000); await P.shot('78-cancel'); document.querySelector('.launch [data-id=close]').click(); await back('the wait is stopped', 8000); P.same(ends[0].cancelled, true, 'cancelled'); P.ok(!document.querySelector('.dialog'), 'nothing to answer'); P.same((await ask('game', { id: find('Never Comes').id })).sessions, 0, 'no time is counted');
  // Closed from Oort.
  ends.length = 0; await inv('launch', { id: find('Quiet Harbour').id, fullscreen: false }); await P.until(() => phases.at(-1) === 'playing', 15000); await P.wait(1500); await inv('close_game'); await back('closed', 20000); P.ok(ends[0].seconds < 5, 'closed from Oort: ' + ends[0].seconds + ' s');
  // Opened from Steam before Play: Oort says so at once, asks Steam nothing, and the game stays open.
  const [own, other] = [990000010, 990000020], quiet = find('Quiet Harbour').id;
  const read = async name => (await P.host('read', RUN + '/Steam/' + name)) || '', asks = async () => (await read('asked.txt')).trim().split(/\r?\n/).length;
  const opened = Date.now(); await P.host('steam_opens', own, 240);
  const pid = await P.until(async () => [...(await read('trace-game.txt')).matchAll(/ game pid=(\d+) created=(\S+)/g)].filter(m => Date.parse(m[2]) >= opened).map(m => +m[1])[0], 20000, 'a game opened from Steam');
  P.same(await P.host('steam_runs'), own, 'Steam says which game runs'); await P.wait(1500); await P.host('front'); await goTo('Quiet Harbour');
  ends.length = 0; phases.length = 0; const requests = await asks(), pressed = performance.now(); await P.press('a');
  const refusal = await P.until(() => document.querySelector('[role=alertdialog]'), 10000, 'Play answers for a game that is already open'), took = (performance.now() - pressed) / 1000;
  P.ok(took < 3, 'at once: ' + took.toFixed(1) + ' s'); P.ok(refusal.textContent.includes('Un jeu est déjà lancé.'), 'it says that a game is already running: ' + refusal.textContent); P.ok(!oort.layers.some(l => l.launch), 'nothing is waited for'); await P.shot('80-already-open');
  await P.press('a'); await P.until(() => oort.layers.length === 1, 5000, 'the refusal closes'); await P.wait(1500);
  P.same([await asks(), phases, ends.length, await P.host('runs', pid)], [requests, [], 0, true], 'Steam is asked nothing, no session starts, the game stays open');
  // The same game still open, but Steam's value is absent or another game's: the launch is what it was.
  const launches = async (id, what) => {
    ends.length = 0; phases.length = 0; await inv('launch', { id, fullscreen: false }); await P.until(() => phases.at(-1) === 'playing', 20000, what + ': the game comes'); P.same(phases[0], 'waiting', what + ': Steam is asked'); await P.wait(1500); await inv('close_game'); await back(what + ': closed', 20000); P.same([ends[0].error ?? null, ends[0].seconds < 14], [null, true], what + ': one session, closed from Oort');
  };
  for (const [says, what] of [[null, 'no value'], [other, 'another game’s number']]) { await P.host('steam_says', says); P.same(await P.host('steam_runs'), says, what); await launches(quiet, what); P.same(await P.host('runs', pid), true, what + ': the game opened before stays open'); }
  await P.host('end', pid); await P.until(async () => !(await P.host('runs', pid)), 10000, 'the game opened from Steam is ended');
  // A value left behind by a game that is gone does not keep it from starting.
  await P.host('steam_says', other); P.same(await P.host('steam_runs'), other, 'a value left behind'); await launches(find('Glass Orchard').id, 'a value left behind');
  // A picture of one's own, then Steam's again; then Steam off, and on.
  const q = find('Quiet Harbour'); let d = await ask('game.picture', { id: q.id, kind: 'cover', path: RUN + '/programs/mine.png' }); P.same(d.pictures, ['cover'], 'a picture of one’s own'); d = await ask('game.picture', { id: q.id, kind: 'cover' }); P.same([d.pictures, d.cover], [[], true], 'Steam’s again');
  await P.integrations(); await P.shot('79-settings'); await P.press('x'); await P.until(async () => (await ask('steam')).on === false, 5000);
  while (oort.layers.length > 1) await P.press('b');
  await P.until(() => oort.library.games.length === 0, 5000, 'its games leave');
  await ask('steam.set', { on: true }); dispatchEvent(new Event('focus'));
  await P.until(() => oort.library.games.length === 5);
  P.ok((await ask('game', { id: q.id })).seconds > 0, 'the time is still there');
});
