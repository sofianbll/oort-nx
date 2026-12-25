/* Playing invented games: files to choose, settings, launch, following what a stub starts, time, crash, close, setup step. */
probe(async P => {
  const ask = oort.ask, inv = window.__TAURI__.core.invoke, find = n => oort.library.games.find(g => g.name === n);
  const fr = document.documentElement.lang === 'fr', word = (a, b) => fr ? a : b;
  const status = document.querySelector('#card-status');
  if (!(await ask('folders')).folders.length) await ask('folders.add', { path: RUN + '/games' });
  dispatchEvent(new Event('focus')); await P.until(() => oort.library.games.length > 20);
  const ends = []; await window.__TAURI__.event.listen('session', e => ends.push(e.payload));
  // The shelf is drawn again after a session: settle first.
  const goTo = async name => { await P.wait(700); const i = oort.library.games.findIndex(g => g.name === name) + 1; await P.press('lt'); for (let k = 0; k < i; k++) { oort.act('right'); await P.wait(20); } await P.wait(150); };
  const refused = async (p, code, what) => { let got = 'nothing'; try { await p; } catch (e) { got = String(e); } P.same(got, code, what); };

  const lunar = find('Lunar Observatory');
  await refused(inv('launch', { id: lunar.id, fullscreen: false }), 'inputs-missing', 'a game without its files does not start');
  await refused(ask('launch.plan', { id: lunar.id }), 'method', 'the page cannot ask for a plan');
  await refused(inv('open_link', { url: 'https://example.com' }), 'link', 'only listed pages open');
  await refused(inv('open_link', { url: 'file:///etc/hosts' }), 'link', 'never a file');
  // The host refuses an existing file; a refusal is not an ended session.
  const blocked = find('Zero Launch');
  P.same(blocked.state, 'ready', 'the refused program is offered on the shelf');
  const history = async () => {
    const { sessions, seconds, last } = await ask('game', { id: blocked.id });
    return [sessions, seconds, last];
  };
  const before = await history();
  await goTo(blocked.name);
  const tile = document.activeElement;
  P.same(P.id(), blocked.id, 'the refused program is focused');
  await P.press('a');
  const refusal = await P.until(() => document.querySelector('[role=alertdialog]'), 8000, 'start refusal');
  P.alert(refusal, tile, word('Détails', 'Details'), 'Start refusal');
  P.question(refusal, [word('Fermer', 'Close'), word('Détails', 'Details')], word('Détails', 'Details'), word('Fermer', 'Close'), 'Start refusal');
  P.same(refusal.querySelector('h1')?.textContent, word('Zero Launch n’a pas démarré', 'Zero Launch did not start'), 'start refusal, not a crash');
  P.ok(refusal.querySelector('p')?.textContent.includes(window.SYSTEM === 'windows'
    ? word('Le programme n’a pas démarré', 'The program did not start')
    : word('Vérifie ses autorisations', 'Check its permissions')), 'localized launch failure reason');
  await P.key('x');
  P.ok(refusal.contains(document.activeElement) && P.focus() === word('Détails', 'Details') && oort.layers.length === 2, 'Details shortcut does not go through the refusal');
  await P.key('Escape');
  P.same(P.id(), blocked.id, 'dismissal restores the refused game');
  P.same(oort.layers.length, 1, 'no launch or alert remains');
  P.same(await history(), before, 'no recorded session, time or last-played date for a refused start');
  P.same(ends.length, 0, 'no session event for a refused start');
  P.same(status.textContent, '', 'no session card is announced for a refused start');
  // Choosing the copy by hand, through the app's own picker.
  await goTo('Lunar Observatory'); await P.press('x'); await P.until(() => document.querySelector('[data-id=input-game]'));
  await P.press('a'); P.same(P.id(), 'input-game', 'A leads to the file to choose'); await P.press('a'); await P.browse(RUN + '/copies'); await P.until(() => P.rows().some(r => r.textContent.includes('lunar.iso')));
  P.ok(![...document.querySelectorAll('.sheet .row')].some(r => r.textContent.includes('.rom')), 'only the kind of file the game takes'); await P.shot('20-file');
  [...document.querySelectorAll('.sheet .row')].find(r => r.textContent.includes('lunar.iso')).click();
  await P.until(async () => document.querySelector('.detail [data-id=primary]')?.textContent.includes(document.documentElement.lang === 'fr' ? 'Jouer' : 'Play')); await P.shot('21-ready');
  const set = await ask('game.setting', { id: lunar.id, setting: 'sens', value: 1.5 }); P.same(set.settings.find(s => s.id === 'sens').text, '1.5', 'a slider is kept');
  const lunarPage = oort.layers.at(-1), playButton = () => lunarPage.el.querySelector('.detail [data-id=primary]');
  const primary = playButton();
  primary.focus(); await P.press('a');
  const launch = await P.until(() => document.querySelector('.launch'));
  P.covered(primary, 'Launch screen');
  P.same([launch.getAttribute('role'), launch.getAttribute('aria-label')],
    ['status', word('Démarrage de Lunar Observatory', 'Starting Lunar Observatory')], 'launch screen announces the game');
  await P.shot('22-launch');
  await refused(inv('launch', { id: find('Harbour').id, fullscreen: false }), 'already-playing', 'one game at a time');
  const sessionEnded = word('Session terminée', 'Session ended');
  await P.until(() => {
    const restored = playButton();
    return status.textContent.includes(sessionEnded) && oort.layers.at(-1) === lunarPage &&
      restored && restored !== primary && restored === document.activeElement;
  }, 12000, 'session status and focus on Play in the redrawn Lunar Observatory page');
  P.same(ends.length, 1, 'the end is announced once'); P.ok(ends[0].seconds >= 2 && ends[0].seconds <= 6, 'played ' + ends[0].seconds + ' s'); P.same(ends[0].crashed, false, 'no crash');
  P.cardStatus(status, sessionEnded);
  await P.shot('23-session-card'); P.ok(document.querySelector('#card.on'), 'the session card shows');
  P.ok((await ask('game', { id: lunar.id })).seconds >= 2, 'the time is kept');
  P.same(P.stats('.detail').map(([label]) => label), [word('Temps de jeu', 'Playtime'), word('Dernière partie', 'Last played'), word('Type', 'Kind')], 'played once: how long, and when');
  if (window.SYSTEM === 'windows' && window.oortHost) await P.host('lunar_timing', lunar.id);
  while (oort.layers.length > 1) await P.press('b');
  P.same(oort.library.games.find(g => g.id === lunar.id).last > 1e9, true, 'last played');
  // A stub that leaves at once: the session is the game's.
  const coast = find('Coast Runner'); let t0 = performance.now(); ends.length = 0;
  await inv('launch', { id: coast.id, fullscreen: false }); await P.until(() => ends.length, 15000); const took = (performance.now() - t0) / 1000;
  P.ok(took > 3.5 && took < 8, 'the session lasts as long as the game the stub started: ' + took.toFixed(1) + ' s');
  // A crash in the game's own words.
  ends.length = 0; await goTo('Broken Compass');
  const crashID = P.id();
  await P.press('a'); await P.until(() => document.querySelector('.dialog'), 12000); await P.shot('24-crash');
  P.ok(P.text('.dialog').includes('wrong edition'), 'the manifest’s own message');
  const alert = document.querySelector('[role=alertdialog]');
  P.alert(alert, document.querySelector(`.shelf [data-id="${CSS.escape(crashID)}"]`),
    word('Détails', 'Details'), 'Crash alert');
  P.question(alert, [word('Fermer', 'Close'), word('Journal', 'Log'), word('Détails', 'Details')], word('Détails', 'Details'), word('Fermer', 'Close'), 'Crash alert');
  await P.press('left', 2); P.same(P.focus(), word('Fermer', 'Close'), 'left reaches the way back');
  await P.press('a'); await P.until(() => oort.layers.length === 1);
  // A program that does not end: closed from Oort.
  ends.length = 0; await goTo('Endless Garden'); await P.press('a'); await P.until(() => document.querySelector('.launch [data-id=close]'), 9000); await P.shot('25-running'); await P.press('a'); await P.until(() => document.querySelector('.dialog'));
  P.question(document.querySelector('[role=alertdialog]'), [word('Annuler', 'Cancel'), word('Fermer le jeu', 'Close Game')], word('Annuler', 'Cancel'), word('Annuler', 'Cancel'), 'Close the game'); await P.press('right'); await P.press('a');
  await P.until(() => ends.length, 12000, 'closed'); P.same(ends[0].crashed, false, 'closing is not a crash'); await P.until(() => oort.layers.length === 1);
  // The same, from the library: Back leaves the launch screen, the game goes on, its keys close it.
  ends.length = 0; await goTo('Endless Garden'); await P.press('a'); await P.until(() => document.querySelector('.launch')); await P.press('b');
  await P.until(() => oort.layers.length === 1 && P.id() === 'primary', 4000, 'Back goes to the library');
  P.same([ends.length, document.querySelectorAll('.shelf .live').length], [0, 1], 'the game still runs, and is marked'); await P.shot('25b-library');
  await refused(inv('launch', { id: find('Harbour').id, fullscreen: false }), 'already-playing', 'one game at a time, from the library too');
  await P.press('right'); P.same(P.id(), 'close', 'Close Game is beside Resume'); await P.press('a'); await P.until(() => document.querySelector('.dialog')); await P.press('right'); await P.press('a');
  await P.until(() => ends.length, 12000, 'closed from the library'); P.same(ends[0].crashed, false, 'closing is not a crash');
  await P.until(() => oort.layers.length === 1 && !document.querySelector('.shelf .live'), 4000, 'the library, without the mark');
  // The setup step, then the game.
  const tidal = find('Tidal Works'); await refused(inv('launch', { id: tidal.id, fullscreen: false }), 'prepare-first', 'set up first');
  await goTo('Tidal Works');
  const tidalTile = document.activeElement;
  await P.press('a'); await P.until(() => document.querySelector('[data-id=option-hd]')); await P.shot('26-setup');
  document.querySelector('.detail [data-id=primary]').focus();
  await P.press('a');
  const progress = await P.until(() => document.querySelector('.wait [role=progressbar]'));
  const stage = document.querySelector('.wait .say'), focused = document.activeElement;
  const initialStage = stage.textContent, value = () => Number(progress.getAttribute('aria-valuenow'));
  const initialValue = value();
  P.same([progress.getAttribute('aria-valuemin'), progress.getAttribute('aria-valuemax'), progress.getAttribute('aria-label')],
    ['0', '1', word('Préparation en cours…', 'Getting ready…')], 'Preparation: named progress with bounds');
  P.same([P.id(), focused.getAttribute('aria-disabled')], ['primary', 'true'], 'preparation keeps focus and disables another start');
  P.covered(tidalTile, 'Preparation');
  P.ok(document.querySelector('.wait [data-id=stop]:not([aria-disabled=true])'), 'Cancel remains available during preparation');
  P.same(stage.getAttribute('role'), 'status', 'Preparation: the stage has a status region');
  await P.until(() => value() > initialValue && stage.textContent !== initialStage, 5000, 'a later preparation stage');
  P.ok(value() <= 1 && value() === Number(progress.style.getPropertyValue('--at')), 'exposed and painted progress advance together');
  P.ok(document.activeElement === focused && document.querySelector('.wait .say') === stage && stage.textContent.trim(),
    'a new stage updates the same region without moving focus');
  await P.shot('27-setting-up');
  const ready = word('Prêt à jouer', 'Ready to play');
  await P.until(() => !progress.isConnected && status.textContent.includes(ready), 12000, 'preparation completes');
  P.same((await ask('game', { id: tidal.id })).state, 'ready', 'preparation makes the game ready');
  P.same(P.id(), 'primary', 'preparation returns focus to Play');
  P.cardStatus(status, ready);
  await P.shot('28-set-up');
  while (oort.layers.length > 1) await P.press('b');
  // Any program, with its arguments.
  await ask('programs.add', { program: P.program(RUN + '/emulator'), args: '--fullscreen "two words"', target: RUN + '/copies/Sunken City.rom' }); dispatchEvent(new Event('focus')); await P.until(() => find('Sunken City')); ends.length = 0;
  await inv('launch', { id: find('Sunken City').id, fullscreen: true }); await P.until(() => ends.length, 10000); P.ok(ends[0].seconds >= 1, 'a program is followed too');
  await refused(inv('launch', { id: find('Glass Forest').id, fullscreen: false }), 'unsupported-placing', 'what is not done is refused');
  await refused(inv('launch', { id: find('Damaged').id, fullscreen: false }), 'manifest-json', 'a broken manifest does not start');
  const art = p => new Promise(r => { const i = new Image(); i.onload = () => r(true); i.onerror = () => r(false); i.src = window.__TAURI__.core.convertFileSrc(p, 'oort-art').replace(/%2F/gi, '/'); });
  P.ok(await art(lunar.id + '/cover'), 'a cover is served'); P.ok(!await art('../../etc/hosts'), 'nothing else is'); P.ok(!await art(lunar.id + '/..%2f..%2fsettings'), 'nor by a path');
});
