/* The library while a game runs, without any window (tests/headless.mjs, steam=<invented Steam>): the host is a stand-in,
   so a game starts, waits, updates and ends exactly when this script says so. At 1440 wide it also crosses every way to
   start a game with every tab: about eight minutes, limit=900. The real windows are in play.js, steam.js,
   windows/windows.js and linux/prove.sh. */
probe(async P => {
  const ask = oort.ask, $ = s => document.querySelector(s), find = n => oort.library.games.find(g => g.name === n);
  const fr = document.documentElement.lang === 'fr', word = (a, b) => fr ? a : b;
  const keys = () => [...oort.layers.at(-1).el.querySelectorAll('.keys .key')].map(k => k.querySelector('span')?.textContent ?? k.dataset.id);
  const asked = async name => (await P.host('did')).filter(x => x[0] === name).length;
  const depth = () => oort.layers.length, onTop = () => oort.layers.at(-1);
  const first = word('Ferme d’abord %@.', 'Close %@ first.'), refusal = name => first.replace('%@', name);
  const said = () => $('.layer:not([hidden]):not([inert]) .help')?.textContent || $('#card-status').textContent;
  const refused = async (act, name, what) => {
    $('#card-status').textContent = ''; const before = depth();
    await act(); await P.until(() => said().includes(refusal(name)), 3000, what);
    P.same(depth(), before, what + ': nothing opens');
  };
  const goTo = async name => { await P.wait(300); const i = oort.library.games.indexOf(find(name)) + 1; await P.press('lt'); for (let k = 0; k < i; k++) { oort.act('right'); await P.wait(20); } await P.wait(150); P.same(P.id(), find(name).id, 'on ' + name); };
  const start = async name => { await goTo(name); await P.press('a'); await P.until(() => onTop().launch, 3000, 'the launch screen of ' + name); };
  const end = async more => { hear('session', { id: $game.id, name: $game.name, seconds: 65, total: 125, crashed: false, ...more }); await P.wait(700); };
  const home = async () => { while (depth() > 1) await P.press('b'); await P.wait(500); };
  const marks = () => [...document.querySelectorAll('.shelf .tile')].filter(e => $live(e)).map(e => e.dataset.id);
  const $live = e => e.querySelector('.face .live');
  let $game = null;

  await ask('folders.add', { path: RUN + '/games' }); await ask('steam.set', { on: true });
  await ask('programs.add', { program: RUN + '/emulator', args: '', target: null, name: 'Paper Boat' });
  dispatchEvent(new Event('focus')); await P.until(() => find('Endless Garden') && find('Quiet Harbour') && find('Paper Boat'), 8000, 'the invented games');

  // Where the system changes windows itself (Steam Deck's game mode), there is no Resume: abilities=restart,quit.
  if (!(await window.__TAURI__.core.invoke('abilities')).includes('resume')) {
    $game = find('Endless Garden'); await start($game.name); await P.press('b'); await P.until(() => P.id() === 'primary', 3000, 'the library');
    P.same(keys(), [word('Fermer le jeu', 'Close Game'), 'Options', 'heart'], 'no Resume'); await P.shot('n1-game-mode');
    await P.press('a'); await P.until(() => $('.dialog'), 3000, 'the question'); return;
  }

  // Back, at once: the library, on the game that runs, and what it offers.
  $game = find('Endless Garden'); await start($game.name); await P.host('did');
  await P.press('b'); await P.until(() => depth() === 1 && P.id() === 'primary', 3000, 'Back goes to the library, on Resume');
  P.same(await asked('stay'), 1, 'and the window is told to stay');
  P.same(keys(), [word('Reprendre', 'Resume'), word('Fermer le jeu', 'Close Game'), 'heart'], 'its keys');
  P.same(marks(), [$game.id], 'the game that runs is marked'); await P.shot('n1-library');
  await P.press('a'); P.same(await asked('resume_game'), 1, 'Resume asks the host, once'); P.same(await asked('launch'), 0, 'and starts nothing');
  // Another game chosen: the mark stays; it does not start.
  const other = find('Harbour'); await goTo(other.name);
  P.same(marks(), [$game.id], 'the mark stays on the game that runs'); await P.shot('n1-other');
  await refused(() => P.press('a'), $game.name, 'another game');
  await P.press('x'); await P.until(() => $('.detail'), 3000, 'the page of another game'); await refused(() => { $('.detail [data-id=primary]').click(); }, $game.name, 'another game, from its page'); await home();
  P.same(await asked('launch'), 0, 'no other game was asked for');
  // Its page says the same.
  await goTo($game.name); await P.press('x'); await P.until(() => $('.detail'), 3000, 'its page');
  P.same([P.id(), ...keys().slice(0, 3)], ['primary', word('Reprendre', 'Resume'), word('Fermer le jeu', 'Close Game'), 'heart'], 'its page: the same keys, on Resume'); await P.shot('n1-page');
  await P.press('a'); P.same(await asked('resume_game'), 1, 'Resume from its page');
  await home(); await goTo($game.name); await P.press('menu'); await P.until(() => $('.shell [data-id=play]'), 3000, 'its options');
  P.ok($('.shell [data-id=play]').textContent.includes(word('Reprendre', 'Resume')), 'its options offer Resume'); await home();
  // The collection: the same mark, and A resumes.
  await goTo($game.name); await P.press('view'); await P.wait(300);
  P.ok($live($(`.grid [data-id="${$game.id}"]`)), 'marked in the collection'); await P.shot('n1-collection');
  await P.press('a'); P.same(await asked('resume_game'), 1, 'A resumes from the collection'); await P.press('view'); await P.wait(300);

  // What would lose the game waits, in a sentence.
  await P.press('home'); await P.until(() => $('.menu'), 3000, 'the menu'); await P.press('up'); await P.until(() => $('.pills [data-id=quit]'));
  $('#card-status').textContent = ''; $('.pills [data-id=quit]').click(); await P.until(() => said().includes(refusal($game.name)), 3000, 'Quit'); P.same(depth(), 1, 'Quit asks nothing'); await P.shot('n1-refused');
  P.ok($('#card.on'), 'on the card'); await P.press('home'); await P.until(() => $('.menu')); P.ok(!$('#card.on'), 'which leaves with the screen it was said on'); await P.press('up'); $('#card-status').textContent = ''; $('.pills [data-id=restart]').click(); await P.until(() => said().includes(refusal($game.name)), 3000, 'Restart');
  P.same([await asked('quit'), await asked('restart')], [0, 0], 'the host is not even asked');
  await P.settings(); $('.side [data-id=c-home]').click(); await P.until(() => $('.list [data-id^="f"]'));
  await refused(() => { const r = $(`.list [data-id="f${RUN}/games"]`) || $('.list .row[data-id^="f/"]'); r.focus(); r.click(); }, $game.name, 'its folder');
  P.same((await ask('folders')).folders.length, 1, 'the folder is still there'); await home();
  await ask('profiles.add', { name: 'Ana' });
  await P.settings(); $('.side [data-id=c-account]').click(); await P.until(() => $('.list [data-id^="p"]:not([aria-disabled])'));
  await refused(() => { const r = [...document.querySelectorAll('.list .row')].find(r => r.textContent.includes('Ana')); r.focus(); r.click(); }, $game.name, 'another profile'); await home();
  await P.integrations(); await refused(() => P.press('x'), $game.name, 'Steam off');
  P.ok($('#card').getBoundingClientRect().bottom <= document.activeElement.getBoundingClientRect().top, 'the card does not cover Steam’s own line'); await P.shot('n1-refused-steam');
  P.same((await ask('steam')).on, true, 'Steam stays on'); await home();

  // Close, for this game only: its question leaves with it, and nothing else moves.
  await goTo($game.name); await P.press('down'); await P.press('right'); P.same(P.id(), 'close', 'Close Game is beside Resume'); await P.press('a');
  await P.until(() => $('.dialog'), 3000, 'the question'); P.same(await asked('close_game'), 0, 'asked first'); await P.shot('n1-question');
  await end(); P.ok(!$('.dialog'), 'the question leaves with its game'); P.same([depth(), P.id()], [1, 'options'], 'the same screen, the same place');
  P.same(keys(), [word('Jouer', 'Play'), 'Options', 'heart'], 'Play is back'); P.same(marks(), [], 'no mark is left');
  P.ok($('#card.on')?.textContent.includes($game.name), 'the session card shows'); P.same(await asked('close_game'), 0, 'nothing was closed');

  // Closed from the library.
  await start($game.name); await P.press('b'); await P.until(() => P.id() === 'primary'); await P.press('right'); await P.press('a'); await P.until(() => $('.dialog')); await P.press('right'); await P.press('a'); await P.wait(200);
  P.same(await asked('close_game'), 1, 'Close Game, once answered'); await end();

  // It ends while a setting is not saved: nothing moves, the draft stays.
  await start($game.name); await P.press('b'); await P.until(() => P.id() === 'primary');
  await P.settings(); await P.press('right'); const row = [...document.querySelectorAll('.list .row')].find(r => r.step && r.dataset.id !== 'appLanguage'); row.focus(); row.click(); await P.until(() => $('.draft'), 3000, 'a change to save');
  const place = () => [depth(), P.id(), $('.draft')?.textContent, $('.col h1')?.textContent], before = place(); await P.shot('n1-draft');
  await end(); P.same(place(), before, 'the change to save is still there'); P.same((await ask('settings')).pending, true, 'and known to the core');
  document.querySelector('.draft [data-id=discard]').click(); await P.wait(300); await home();
  // A name being typed is kept too.
  await goTo('Paper Boat'); $game = find('Paper Boat'); await P.press('a'); await P.until(() => onTop().launch); await P.press('b'); await P.until(() => P.id() === 'primary');
  await P.press('menu'); await P.until(() => $('.shell [data-id=remove]'));
  await refused(() => { $('.shell [data-id=remove]').focus(); $('.shell [data-id=remove]').click(); }, $game.name, 'removing the game that runs');
  $('.side [data-id=g1]').click(); await P.until(() => $('[data-id=rename]')); $('[data-id=rename]').click(); await P.until(() => $('.typing input')); $('.typing input').value = 'Half a na';
  await end(); P.same([$('.typing input')?.value, P.id()], ['Half a na', 'q'], 'what was being typed is kept'); await home();

  // Steam waits, then updates, then plays.
  $game = find('Quiet Harbour'); await start($game.name); await P.press('b'); await P.until(() => P.id() === 'primary');
  P.same(keys(), [word('Annuler', 'Cancel'), 'Options', 'heart'], 'Steam is waited for: Cancel, Options'); P.ok($('.info .say').textContent.includes('Steam'), 'and why'); await P.shot('n2-waiting');
  hear('steam', { id: $game.id, phase: 'updating' }); await P.wait(200); P.ok($('.info .say').textContent.includes(word('à jour', 'updating')), 'an update is said'); P.same(P.id(), 'primary', 'the focus stays'); await P.shot('n2-updating');
  P.same([marks(), !!$(`.shelf [data-id="${$game.id}"] .todo`), $(`.shelf [data-id="${$game.id}"]`).ariaLabel.includes('Steam')], [[], true, true], 'marked as awaited, not as running');
  await P.press('menu'); const line = await P.until(() => $('.shell [data-id=play]'), 3000, 'its options'), arrow = String.fromCodePoint(0xE037);
  P.ok(line.textContent.includes(word('Annuler', 'Cancel')) && line.textContent.includes('Steam') && !line.textContent.includes(arrow), 'its options: Cancel, why, and no arrow of Play'); await P.shot('n2-options'); await home(); await goTo($game.name);
  await P.press('x'); await P.until(() => $('.detail')); P.same(keys().slice(0, 2), [word('Annuler', 'Cancel'), 'Options'], 'its page too'); P.ok($('.detail .say').textContent.includes('Steam'), 'with the sentence'); await P.shot('n2-page');
  await P.press('a'); P.same(await asked('close_game'), 1, 'Cancel tells the host, without a question');
  hear('steam', { id: $game.id, phase: 'playing' }); await P.until(() => keys()[0] === word('Reprendre', 'Resume'), 3000, 'then Resume, on its page');
  await end({ cancelled: true, seconds: undefined, total: undefined }); P.ok($('.detail') && !$('.dialog'), 'cancelled: its page stays, nothing to answer'); await home();

  // No time is told when none was kept.
  const quiet = async (what, more, then) => {
    await start($game.name); await P.press('b'); await P.until(() => P.id() === 'primary'); $('#card.on')?.classList.remove('on');
    hear('session', { id: $game.id, ...more }); const d = await P.until(() => $('.dialog'), 3000, what);
    P.ok(d.textContent.includes(word('Temps de jeu non enregistré', 'Play time not saved')) && d.textContent.includes($game.name), what + ': said, with the game'); P.ok(!$('#card.on') && !/\d+ (min|h)/.test(d.textContent), what + ': no time');
    then(); await P.shot('n1-' + what); await P.press('a'); await P.until(() => !$('.dialog'));
  };
  // A start that was not saved counts for nothing; an end that was not saved leaves the last sign of life.
  const uncounted = word('n’est pas comptée', 'is not counted'), partly = word('La fin de cette partie', 'The end of this session');
  const says = (yes, no, what) => { const d = $('.dialog').textContent; P.same([d.includes(yes), d.includes(no)], [true, false], what); };
  await quiet('uncounted', { cancelled: true, uncounted: 'disk' }, () => says(uncounted, partly, 'not counted at all'));
  await quiet('disk', { error: 'disk' }, () => says(partly, uncounted, 'its end only')); await quiet('session', { error: 'session', uncounted: 'profile' }, () => says(uncounted, partly, 'not counted at all'));
  // A crash is not hidden by a time that was not saved.
  for (const [what, more, sentence] of [['crash-uncounted', { error: 'session', uncounted: 'disk' }, uncounted], ['crash-disk', { error: 'disk' }, partly]]) {
    await start($game.name); hear('session', { id: $game.id, name: $game.name, crashed: true, message: null, ...more }); const d = await P.until(() => $('.dialog'), 3000, what);
    P.same([d.querySelector('h1').textContent.includes($game.name), d.textContent.includes(word('s’est fermé', 'closed with an error')) || d.textContent.includes(word('erreur', 'error')), d.textContent.includes(sentence), !![...d.querySelectorAll('.key')].at(-1).textContent.match(/^(Log|Journal)/)], [true, true, true, true], what + ': the crash, the time, the log');
    const ideas = [...d.querySelectorAll('p')]; P.same([ideas.length, d.getAttribute('aria-describedby')], [3, ideas.map(p => p.id).join(' ')], what + ': one paragraph for each idea, all read aloud');
    await P.shot('n1-' + what); await P.press('b'); await P.until(() => !$('.dialog'));
  }

  // Started from Not played yet: it counts as played at once, and stays the game Back shows.
  const tabs = () => [...document.querySelectorAll('.tabs [role=tab]')], tab = async name => { tabs().find(x => x.textContent === name).click(); await P.wait(400); }, chosen = () => tabs().find(x => x.ariaSelected === 'true').textContent;
  const unplayed = word('Pas encore joués', 'Not played yet'), all = word('Tous les jeux', 'All games'), resuming = word('Reprendre', 'Resume');
  const there = what => P.same([chosen(), depth(), keys()[0], marks()], [all, 1, resuming, [$game.id]], what);
  $game = find('Harbour'); await tab(unplayed); await start($game.name); let session = await ask('session.start', { id: $game.id });
  await P.press('b'); await P.until(() => depth() === 1, 3000, 'Back'); await P.wait(500); there('a game played for the first time is not lost by its tab'); P.same(P.id(), 'primary', 'on Resume'); await P.shot('n1-first-time');
  await refused(() => { $('#card-status').textContent = ''; P.press('home').then(() => P.press('up')).then(() => $('.pills [data-id=quit]').click()); return P.until(() => said().includes(refusal($game.name)) && depth() === 1); }, $game.name, 'Quit, again');
  P.ok($('#card.on'), 'the card says it'); await ask('session.end', { session, code: 0 }); await end({ cancelled: true }); P.ok(!$('#card.on'), 'and leaves with the game');
  // The same while Steam is waited for: the tab stays until the game counts as played, then follows it.
  $game = find('Quiet Harbour'); await tab(unplayed); await start($game.name); await P.press('b'); await P.until(() => P.id() === 'primary'); P.same(chosen(), unplayed, 'not played yet while Steam is waited for');
  session = await ask('session.start', { id: $game.id }); hear('steam', { id: $game.id, phase: 'playing' }); await P.settings(); await home(); there('played since, with Settings open meanwhile');
  await tab(unplayed); P.same([chosen(), marks()], [unplayed, []], 'the player may still look at the other tab'); await tab(all);
  await ask('session.end', { session, code: 0 }); await end();
  // Started from its page, which reads the library again as it closes, together with Back: the same game is shown, and A resumes it.
  for (const [name, view, steam] of [['Harbour II', 'spotlight'], ['Coast Runner', 'collection'], ['Glass Orchard', 'spotlight', true]]) {
    const what = `played for the first time from its page, ${steam ? 'Steam' : view}`, grid = view === 'collection';
    $game = find(name); await tab(unplayed); await goTo(name); if (grid) { await P.press('view'); await P.wait(300); }
    await P.press('x'); await P.until(() => $('.detail'), 3000, 'the page of ' + name); await P.press('a'); await P.until(() => onTop().launch, 3000, 'the launch screen of ' + name);
    session = await ask('session.start', { id: $game.id }); if (steam) { hear('steam', { id: $game.id, phase: 'playing' }); await P.wait(200); }
    await P.host('did'); await P.press('b'); await P.until(() => depth() === 1, 3000, 'Back'); await P.wait(900);
    P.same([chosen(), $('.info h1, .gridinfo h1')?.textContent || $('.info h1 img, .gridinfo h1 img')?.alt, P.id()], [all, name, grid ? $game.id : 'primary'], what); await P.shot('n1-from-page-' + (steam ? 'steam' : view));
    await P.press('a'); P.same([await asked('resume_game'), $('#card.on.note')], [1, null], what + ': A resumes it');
    await ask('session.end', { session, code: 0 }); await end(); if (grid) { await P.press('view'); await P.wait(300); }
  }
  // It ends before anything was read again: still there, on Play.
  $game = find('Twice Awake'); await tab(unplayed); await start($game.name); await P.press('b'); await P.until(() => P.id() === 'primary');
  session = await ask('session.start', { id: $game.id }); hear('steam', { id: $game.id, phase: 'playing' }); await P.wait(200); await ask('session.end', { session, code: 0 }); await end();
  P.same([chosen(), keys()[0], P.id(), $('.shelf [aria-selected=true]')?.dataset.id ?? $game.id], [all, word('Jouer', 'Play'), 'primary', $game.id], 'its end: Play is back, on the same game');
  // An error of the game itself is said as before.
  $game = find('Endless Garden'); await start($game.name); await P.press('b'); await P.until(() => P.id() === 'primary'); await end({ crashed: true }); P.ok($('.dialog h1').textContent.includes($game.name), 'a crash is still said'); await P.press('a'); await P.until(() => !$('.dialog'));

  // Behind another window, nothing is heard.
  await start($game.name); await P.press('b'); await P.until(() => P.id() === 'primary'); await P.wait(400);
  document.hasFocus = () => false; const heard = oort.sounds.played; await end(); P.same(oort.sounds.played, heard, 'no sound behind another window'); delete document.hasFocus;
  await P.press('right'); await P.wait(300); P.ok(oort.sounds.played > heard, 'and sounds again in front');

  // Every way to start a game, over every tab, held by that tab or not: Back shows the game that runs, never one the tab chose.
  // The core says which tab holds it once it counts as played. It does not depend on the size: once, at the widest.
  if (innerWidth < 1440) return P.say('ways to start a game: at 1440 only');
  await ask('game.favorite', { id: find('Harbour').id, on: true });
  const NAMES = ['All games', 'Installed', 'Favorites', 'Recently played', 'Not played yet'], places = [...NAMES.map(name => ({ name, tab: name })), { name: 'Steam games', tab: 'All games', source: 'steam' }];
  P.same(tabs().length, NAMES.length, 'every tab is known here');
  const holds = async (at, id) => (await ask('library', { tab: at.tab, source: at.source })).games.some(g => g.id === id);
  const open = async at => {
    if (!at.source) return tab(tabs()[NAMES.indexOf(at.name)].textContent);
    await P.integrations(); const press = async id => { const e = await P.until(() => onTop().el.querySelector(`[data-id="${id}"]`), 3000, id); e.focus(); e.click(); await P.wait(200); };
    await press('steam'); await press('next.browse'); await P.until(() => depth() === 1 && chosen() === 'Steam', 3000, 'the Steam games'); await P.wait(300);
  };
  const launched = () => P.until(() => onTop().launch, 3000, 'the launch screen, ' + $game?.name), page = async () => { await P.until(() => $('.detail') && onTop().id, 3000, 'a page'); await P.wait(200); };
  const played = () => $('.detail [data-id=primary]').click(), options = async () => { await P.press('menu'); (await P.until(() => $('.shell [data-id=play]'), 3000, 'its options')).click(); };
  // A game of this tab, not its first one when there are others; the ring is put on it.
  const here = async () => { const ready = oort.library.games.filter(g => g.state === 'ready'); $game = { ...ready[Math.min(2, ready.length - 1)] }; if ($('.grid')) $(`.grid [data-id="${$game.id}"]`).focus(); else await goTo($game.name); };
  // A game played before, by the Activity Center: one this tab does not hold, if there is one.
  const recent = async at => { const last = (await ask('library', { tab: 'Recently played', sort: 'recent' })).games.slice(0, 5); let g = last[0]; for (const x of last) if (!await holds(at, x.id)) { g = x; break; } $game = { ...g }; };
  const center = async row => { await P.press('home'); await P.until(() => $('.menu'), 3000, 'the menu'); $('.menu [data-id=activity]').click(); await P.until(() => onTop().activity, 3000, 'the Activity Center'); (await P.until(() => onTop().el.querySelector(`[data-id="${row}"]`), 3000, 'its row')).click(); await page(); };
  const activity = async at => { await recent(at); await center($game.id); };
  const failed = async what => { const d = await P.until(() => $('.dialog'), 3000, what); [...d.querySelectorAll('.key')].find(k => /^(Détails|Details)/.test(k.textContent)).click(); await page(); played(); };
  const ready = (progress, end) => hear('prepare', { id: $game.id, progress, end }), unpacking = { value: .4, text: 'Unpacking' };
  const search = async () => {
    const g = (await ask('library', { tab: 'All games' })).games.find(g => g.name === 'Harbour II'); $game = { ...g }; await P.press('y'); const q = await P.until(() => $('.find input'), 3000, 'the search'); q.value = g.name; q.dispatchEvent(new Event('input'));
    (await P.until(() => $(`.found [data-id="${g.id}"]`), 3000, 'the game found')).click(); await P.until(() => depth() === 1 && P.id() === g.id, 3000, 'the library, on it'); await P.press('a');
  };
  const ways = {
    'its tile': async () => { await here(); await P.press('a'); },
    'Play under the shelf': async () => { await here(); await P.press('down'); await P.press('a'); },
    'Ctrl Enter': async () => { await here(); await P.key('Enter', { ctrlKey: true }); },
    'its page': async () => { await here(); await P.press('x'); await page(); played(); },
    'its options': async () => { await here(); await options(); },
    'the options of its page': async () => { await here(); await P.press('x'); await page(); await options(); },
    'the Activity Center': async at => { await activity(at); played(); },
    'a right click on its tile': async () => { await here(); await P.host('click', ...P.at(`.shelf [data-id="${$game.id}"]`), 'right'); (await P.until(() => $('.shell [data-id=play]'), 3000, 'its options')).click(); },
    'the Details of a crash': async at => { await activity(at); played(); await launched(); hear('session', { id: $game.id, name: $game.name, crashed: true }); await failed('the crash'); },
    'the Details of a start that failed': async at => { await activity(at); played(); await launched(); hear('session', { id: $game.id, name: $game.name, error: 'steam-not-started' }); await failed('the failed start'); },
    'the Details of a setup that failed': async at => { await recent(at); ready(unpacking); ready(undefined, { code: 3 }); await failed('the failed setup'); },
    'the Activity Center, getting ready': async at => { await recent(at); ready(unpacking); await center('preparing'); ready(undefined, { done: true }); await P.wait(400); played(); },
    'Settings, Programs': async () => { $game = { ...(await ask('library', { tab: 'All games' })).games.find(g => g.name === 'Paper Boat') }; await P.settings(); $('.side [data-id=c-home]').click(); (await P.until(() => $('.list [data-id^="prog-"]'), 3000, 'the programs')).click(); (await P.until(() => $('.shell [data-id=play]'), 3000, 'its options')).click(); },
    'the search': search,
    'the search, over another page': async () => { await here(); await P.press('x'); await page(); await search(); },
  };
  const back = async (what, at, way) => {
    await launched(); const held = way.includes('search') ? { tab: 'All games' } : at; session = await ask('session.start', { id: $game.id });
    if ($game.kind === 'steam') { hear('steam', { id: $game.id, phase: 'playing' }); await P.wait(100); }
    const stays = await holds(held, $game.id), where = !stays || held.tab === 'All games' && !held.source ? all : held.source ? 'Steam' : tabs()[NAMES.indexOf(held.name)].textContent;
    await P.host('did'); await P.press('b');
    // Settings closes on the chosen tile, as at any other time; Back itself lands on Resume.
    const over = !!$('.draft'); if (over) { P.same(depth(), 2, what + ': the change to save stays'); $('.draft [data-id=discard]').click(); }
    await P.until(() => depth() === 1, 3000, 'Back, ' + what); await P.wait(500);
    const grid = !!$('.grid'), tile = $(`.shelf [data-id="${$game.id}"], .grid [data-id="${$game.id}"]`), shown = [chosen(), $('.info h1, .gridinfo h1')?.textContent || $('.info h1 img, .gridinfo h1 img')?.alt, P.id(), !!tile && !!$live(tile), ...keys().slice(0, 2)];
    await P.press('a');
    P.same([...shown, await asked('resume_game')], [where, $game.name, grid || over ? $game.id : 'primary', true, ...(grid ? [] : [resuming, word('Fermer le jeu', 'Close Game')]), 1], `${what}${stays ? '' : ', which does not hold it'}`);
    await ask('session.end', { session, code: 0 }); hear('session', { id: $game.id, name: $game.name, seconds: 65, total: 125, crashed: false }); await P.wait(300); while (depth() > 1) await P.press('b');
  };
  // The collection draws its own choice: its tiles, and each kind of page that closes over it.
  const collection = ['its tile', 'its page', 'the Activity Center', 'Settings, Programs'];
  for (const view of ['shelf', 'collection']) {
    if (view === 'collection') { await P.press('view'); await P.until(() => $('.grid'), 3000, 'the collection'); }
    for (const at of places) for (const [way, go] of Object.entries(ways)) { if (view === 'collection' && !collection.includes(way)) continue; await open(at); await go(at); await back(`${view}, ${at.name}, ${way}`, at, way); }
  }
  // The same over Settings with a change to save, which stays on screen until it is answered.
  await tab(all); await P.press('view'); await P.until(() => $('.shelf'), 3000, 'the shelf'); const favorites = places[2]; await open(favorites); await P.settings(); await P.press('right');
  const step = [...document.querySelectorAll('.list .row')].find(r => r.step && r.dataset.id !== 'appLanguage'); step.focus(); step.click(); await P.until(() => $('.draft'), 3000, 'a change to save');
  await activity(favorites); played(); await back('shelf, Favorites, the Activity Center over a change to save', favorites, 'activity');
});
