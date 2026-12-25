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
  if ((await oort.ask('hello')).system !== 'linux') return;

  // Applications of the menu and links of Steam (scripts/fixtures.py, with --steam).
  const at = id => active().querySelector(`[data-id="${CSS.escape(id)}"]`), folder = RUN + '/shortcuts', help = () => active().querySelector('.help').textContent;
  const what = id => [at(id).querySelector('.what').firstChild.textContent, at(id).querySelector('small')?.textContent], list = () => [...active().querySelectorAll('.list .row')].map(e => e.dataset.id.slice(folder.length + 1));
  const french = document.documentElement.lang === 'fr', say = (en, fr) => french ? fr : en;
  await oort.ask('steam.where', { path: RUN + '/Steam' });
  const sheet = async () => { at('program').click(); await P.until(() => at('add')); };
  const pick = async () => { at('program').click(); await P.until(() => active().querySelector('.files .list :is(.row,.key)')); if (!at(folder + '/a.desktop')) { await P.press('b'); await P.until(() => at(folder)); at(folder).click(); await P.until(() => at(folder + '/a.desktop')); } };
  await sheet(); await pick(); await P.shot('04-applications');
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
