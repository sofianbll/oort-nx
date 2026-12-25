/* The first game: no detour to a list of projects. A synthetic folder is added by the core. */
probe(async P => {
  const active = () => document.querySelector('.layer:not([inert])'), empty = () => active().querySelector('.empty');
  await P.until(empty); await P.shot('01-vide');
  P.same([...empty().querySelectorAll('button')].map(b => b.querySelector('.what')?.textContent.trim()), [document.documentElement.lang === 'fr' ? 'Ajouter un jeu' : 'Add game'], 'one way to add on the empty home');
  P.same(P.id(), 'add', 'the empty home is already on Add game');
  P.pad(); await P.wait(350); await P.button(0);
  await P.until(() => active().querySelector('.sheet'));
  await P.shot('02-ajouter');
  P.same([...active().querySelectorAll('.sheet .row')].map(b => b.dataset.id).filter(id => id !== 'steam'), ['program', 'folder'], 'Add game keeps programs and folders');
  await P.press('b'); await P.until(() => oort.layers.length === 1);
  await oort.ask('folders.add', { path: RUN + '/games' });
  dispatchEvent(new Event('focus')); await P.until(() => active().querySelector('.shelf .tile[data-id=add]'));
  await P.shot('03-jeux');
  P.same([...active().querySelectorAll('.shelf .tile')].slice(0, 2).map(b => b.dataset.id), ['add', oort.library.games[0].id], 'no gap or other card before the first game');
  P.same([...active().querySelectorAll('.shelf .tile')].slice(0, 2).map(b => b.dataset.i), ['0', '1'], 'the two tiles are next to each other');
  P.same(P.id(), oort.library.games[0].id, 'the first game has the focus');
  await P.press('lt'); P.same(P.id(), 'add', 'the first tile opens Add game');
  await P.press('a'); await P.until(() => active().querySelector('.sheet')); P.ok(active().querySelector('[data-id=folder]'), 'a folder of games is still offered');
  const at = id => active().querySelector(`[data-id="${CSS.escape(id)}"]`), offered = () => [...active().querySelectorAll('.sheet .row')].filter(e => e.dataset.id !== 'browse');
  const system = (await oort.ask('hello')).system, addProgram = async () => { at('program').click(); await P.until(() => at('browse')); };
  if (system === 'windows' && !window.HEADLESS) {
    // This machine's own Start menu, read by the installed app: its names stay out of the pictures and of the report.
    const from = performance.now(); await addProgram(); await P.until(() => offered().length);
    const lines = offered().map(e => e.querySelector('small').textContent), left = [...await oort.ask('folders').then(f => f.programs)];
    P.say('programs offered:', lines.length, 'in', Math.round(performance.now() - from), 'ms');
    P.ok(lines.every(l => /^[a-z]:\\.+\.(exe|bat|cmd)$/i.test(l)), 'each is a program of this computer');
    P.ok(!lines.some(l => /\\(unins[^\\]*|oort[ -]?nx)\.exe$/i.test(l)), 'no uninstaller, and not Oort NX');
    offered()[0].click(); await P.until(() => at('add')); P.ok(at('name').querySelector('.value,.what').textContent, 'its page is filled in');
    await P.press('b'); await P.until(() => at('browse')); P.same((await oort.ask('folders')).programs.length, left.length, 'B adds nothing');
  }
  if (system !== 'linux') return;

  // The programs of the player's menu (scripts/fixtures.py), then the file picker.
  const programs = async () => (await oort.ask('folders')).programs.length, value = id => at(id).querySelector('.value')?.textContent ?? at(id).textContent;
  await addProgram(); await P.until(() => offered().length); await P.shot('03-programmes-trouves');
  P.same(offered().map(e => e.querySelector('.what').firstChild.textContent), ['Amber Rally', 'Paper Kite', 'Quiet Meadow'], 'each once, by name; not the uninstaller, the one that left or the one put away');
  P.same([P.id(), active().querySelectorAll('h2').length], [offered()[0].dataset.id, 2], 'the first has the focus');
  await P.press('rt'); P.same(P.id(), 'browse', 'the last line, to browse'); await P.press('lt'); await P.press('down'); const kite = P.id(); await P.press('a'); await P.until(() => at('add')); await P.shot('03-programme-rempli');
  P.ok(value('name').includes('Paper Kite') && value('args').includes('--kite "two words"'), 'its page is filled in: name and options');
  await P.press('b'); await P.until(() => at('browse')); P.same([P.id(), await programs()], [kite, 0], 'B adds nothing, back on the same line');
  await P.press('b'); await P.until(() => at('folder'));
  // Nothing found, or the menu does not read: only the way to browse, ready, and no message.
  const core = window.__TAURI__.core, invoke = core.invoke; let menu = null;
  core.invoke = (name, args) => menu && name === 'core' && args.method === 'programs.found' ? menu(args.params) : invoke(name, args);
  try {
    for (const [tag, answer] of [['vide', async () => ({ programs: [] })], ['refusee', async () => { throw 'disk'; }]]) {
      menu = answer; await addProgram(); await P.wait(100); if (tag === 'vide') await P.shot('03-aucun-programme');
      P.same([P.id(), offered().length, active().querySelectorAll('h2').length, active().querySelector('.help').textContent, !!document.querySelector('#card.on')], ['browse', 0, 0, '', false], tag + ': the focus is on Browse, and nothing is said');
      await P.press('a'); await P.until(() => active().querySelector('.files .list :is(.row,.key)')); P.ok(true, tag + ': and it opens'); at('cancel').click(); await P.until(() => at('browse')); await P.press('b'); await P.until(() => at('folder'));
    }
    // A long menu: the page is there, browsing works between two parts, and the list comes in without moving the focus.
    let parts = 0, open = false; const long = Array.from({ length: 2000 }, (_, i) => ({ name: `Program ${i}`, path: `/menu/${i}`, link: { kind: 'app', found: true } }));
    menu = async () => { await P.wait(100); parts++; return open ? { programs: long } : { more: true }; };
    await addProgram(); P.same([P.id(), offered().length], ['browse', 0], 'browsing does not wait for the menu');
    await P.press('a'); await P.until(() => active().querySelector('.files .list :is(.row,.key)')); const seen = parts; await P.wait(300); P.ok(parts > seen, 'the menu is still being read behind the file picker');
    at('cancel').click(); await P.until(() => at('browse')); open = true; await P.until(() => offered().length === 2000);
    const box = at('browse').getBoundingClientRect(); P.ok(P.id() === 'browse' && box.bottom <= innerHeight && box.top >= 0, 'the focus stays on Browse, in sight');
    let slow = 0; for (const key of ['up', 'up', 'lt', 'down', 'down', 'rt']) { const t = performance.now(); oort.act(key); await new Promise(r => requestAnimationFrame(() => setTimeout(r))); slow = Math.max(slow, performance.now() - t); }
    P.say('2000 programs: a press takes', Math.round(slow), 'ms at most'); P.ok(slow < 250, 'the page still answers with 2,000 programs');
  } finally { core.invoke = invoke; }
  await P.press('b'); await P.until(() => at('folder'));

  // Applications of the menu and links of Steam (scripts/fixtures.py, with --steam).
  const folder = RUN + '/shortcuts', help = () => active().querySelector('.help').textContent;
  const what = id => [at(id).querySelector('.what').firstChild.textContent, at(id).querySelector('small')?.textContent], list = () => [...active().querySelectorAll('.list .row')].map(e => e.dataset.id.slice(folder.length + 1));
  const french = document.documentElement.lang === 'fr', say = (en, fr) => french ? fr : en;
  await oort.ask('steam.where', { path: RUN + '/Steam' });
  const pick = async (from = 'browse') => { at(from).click(); await P.until(() => active().querySelector('.files .list :is(.row,.key)')); if (!at(folder + '/a.desktop')) { await P.press('b'); await P.until(() => at(folder)); at(folder).click(); await P.until(() => at(folder + '/a.desktop')); } };
  await addProgram(); await pick(); await P.shot('04-applications');
  P.same(list(), ['damaged.desktop', 'b.desktop', 'a.desktop', 'Quiet Harbour.url'], 'by the names shown; a link to a site is left out');
  P.same(what(folder + '/a.desktop'), ['Lantern Cove', say('Installed application', 'Application installée')], 'an application has its own name');
  P.same(what(folder + '/b.desktop'), ['Glass Lighthouse', say('Shortcut · the program is no longer there', 'Raccourci · le programme n’est plus là')], 'its program left');
  P.same(what(folder + '/damaged.desktop'), ['damaged.desktop', say('This shortcut could not be read.', 'Ce raccourci est illisible.')], 'an entry that does not read');
  P.same(what(folder + '/Quiet Harbour.url'), ['Quiet Harbour', say('Shortcut · opens Steam', 'Raccourci · ouvre Steam')], 'a game of Steam’s');
  P.same(list().map(id => at(folder + '/' + id).getAttribute('aria-disabled')), ['true', 'true', null, null], 'what would not start is grey');
  at(folder + '/b.desktop').click(); await P.wait(200); P.ok(active().querySelector('.files') && !document.querySelector('#card.on'), 'and is not chosen; its line says why, no card repeats it');

  at(folder + '/a.desktop').click(); await P.until(() => at('add')); await P.until(() => /Lantern/.test(at('name').textContent)); await P.shot('05-application-choisie');
  P.same(at('program').querySelector('.value').textContent, 'Lantern Cove', 'its name, not its file’s');
  const before = oort.library.games.length;
  at('add').click(); await P.until(() => oort.layers.length === 1); await P.until(() => oort.library.games.length === before + 1);
  const added = oort.library.games.find(g => g.name === 'Lantern Cove'), plan = await oort.ask('launch.plan', { id: added.id });
  P.same([plan.program, plan.args, plan.directory], [RUN + '/emulator', ['--wide', 'two words'], RUN + '/copies'], 'its program, its options, its folder');

  // Another program chosen on the page: the options of the first leave wherever the player put them, the player's own stay.
  const type = async text => { at('args').click(); await P.until(() => active().querySelector('input')); const i = active().querySelector('input'); i.value = text; i.dispatchEvent(new Event('input', { bubbles: true })); await P.key('Enter'); await P.until(() => at('add')); };
  await P.key('n', { ctrlKey: true }); await P.until(() => at('program')); await addProgram(); await P.until(() => offered().length);
  offered().find(e => e.textContent.includes('Paper Kite')).click(); await P.until(() => at('add')); await type('--mine ' + at('args').querySelector('.value').textContent);
  await pick('program'); at(folder + '/a.desktop').click(); await P.until(() => at('add') && /Lantern/.test(at('program').textContent));
  P.same(value('args'), '--wide "two words" --mine', 'only the options of the program it starts, and the player’s');
  await P.press('b'); await P.until(() => at('browse')); await P.press('b'); await P.press('b'); await P.until(() => oort.layers.length === 1);

  // Dropped on the window: the same rules, and the refusal is said at once.
  for (const [file, no] of [['b.desktop', say('The program was not found.', 'Programme introuvable.')], ['Site.url', say('This link does not open a game Steam installed on this computer.', 'Ce lien n’ouvre pas un jeu installé par Steam sur cet ordinateur.')],
    ['Quiet Harbour.url', say('Turn on Steam to add the games it installed.', 'Active Steam pour ajouter les jeux qu’il a installés.')]]) {
    await oort.dropped([folder + '/' + file]); await P.until(() => at('add')); await P.until(() => help());
    P.same([help(), at('add').getAttribute('aria-disabled')], [no, 'true'], file + ' is refused with its reason');
    if (file === 'Site.url') await P.shot('06-lien-refuse');
    await P.press('b'); await P.until(() => oort.layers.length === 1);
  }
  await oort.ask('steam.set', { on: true });
  await oort.dropped([folder + '/Quiet Harbour.url']); await P.until(() => at('add')); await P.until(() => /Quiet Harbour/.test(at('program').textContent)); await P.shot('07-lien-steam');
  P.same([...active().querySelectorAll('.sheet .row')].map(e => e.dataset.id), ['program', 'add'], 'nothing to fill in that Steam would not read');
  at('add').click(); await P.until(() => oort.layers.length === 1);
  const harbours = oort.library.games.filter(g => g.name === 'Quiet Harbour');
  P.same(harbours.map(g => g.kind), ['steam'], 'the library’s own entry, no second one');
});
