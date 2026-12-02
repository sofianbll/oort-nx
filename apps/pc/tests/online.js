/* Information online: off until asked, found, not found, the ways a service fails, another result, off and cleared. */
probe(async P => {
  const ask = oort.ask, inv = window.__TAURI__.core.invoke, find = n => oort.library.games.find(g => g.name === n);
  const refused = async (p, code, what) => { const t0 = performance.now(); let got = 'nothing'; try { await p; } catch (e) { got = String(e); } P.same(got, code, `${what} (${((performance.now() - t0) / 1000).toFixed(1)} s)`); };
  await ask('folders.add', { path: RUN + '/games' }); await ask('programs.add', { program: P.program(RUN + '/programs/lb_x64'), name: 'Lamp Keeper' }); dispatchEvent(new Event('focus')); await P.until(() => oort.library.games.length > 20); await P.wait(1500);
  const bay = find('Lamp Keeper'); P.ok(bay.mark && !bay.cover, 'the program has its own icon'); P.same(oort.library.games.some(g => g.look), false, 'nothing is looked for');
  await refused(inv('online_search', { id: bay.id, text: 'Lamp Keeper' }), 'online-off', 'off means off'); await refused(ask('online.start', { id: bay.id }), 'method', 'the page cannot start one'); await refused(ask('online.answer', { status: 200, text: '{}' }), 'method', 'nor answer one');
  const sent = async () => ((await P.host('read', RUN + '/online-log.txt')) || '').split('\n').map(l => l.trim()).filter(Boolean).map(l => JSON.parse(l));
  if (window.oortHost) P.same((await sent()).length, 0, 'not one question went out');
  const goTo = async name => { await P.wait(500); const i = oort.library.games.indexOf(find(name)) + 1; await P.press('lt'); for (let k = 0; k < i; k++) { oort.act('right'); await P.wait(20); } await P.wait(500); };
  await goTo('Lamp Keeper'); await P.shot('80-icon'); await P.press('view'); await P.wait(400); document.querySelector(`.grid [data-id="${bay.id}"]`).focus(); await P.wait(300); await P.shot('81-icon-cover'); await P.press('view');
  // Asked from the game's page: the question says what it does.
  await P.press('x'); await P.until(() => document.querySelector('.detail [data-id=look]')); await P.wait(300); await P.shot('82-page-before'); document.querySelector('.detail [data-id=look]').click(); await P.until(() => document.querySelector('.shell [data-id=online]')); await P.wait(300); await P.shot('83-options'); document.querySelector('.shell [data-id=online]').click(); await P.until(() => document.querySelector('.dialog')); await P.shot('84-asked'); P.ok(/Wikidata/.test(P.text('.dialog')), 'it says where it asks'); await P.press('right'); await P.press('a');
  await P.until(() => document.querySelector('.sheet [data-id=c0]'), 30000, 'results for the name'); await P.shot('85-results'); P.same(document.querySelectorAll('.sheet .row').length, 3, 'one result, the name, none'); await P.press('b'); await P.wait(300); while (oort.layers.length > 1) await P.press('b');
  // Found by itself.
  await P.until(async () => (await ask('game', { id: bay.id })).about, 60000, 'found'); await P.wait(1600); await goTo('Lamp Keeper'); await P.shot('86-found'); let d = await ask('game', { id: bay.id });
  P.same([d.year, d.developer, d.cover, d.hero, d.logo, d.source, d.look], ['2023', 'Invented Works', true, true, false, 'Steam', false], 'what was found'); P.ok(d.genres.length === 2, 'genres ' + d.genres); await P.press('x'); await P.until(() => document.querySelector('.detail .about')); await P.wait(500); await P.shot('87-page'); document.querySelector('.detail .facts').scrollIntoView({ block: 'center' }); await P.shot('88-details'); while (oort.layers.length > 1) await P.press('b');
  // Wikipedia where the store has nothing.
  const tidal = find('Tidal Works'); await inv('online_look', { ids: [tidal.id], front: true }); await P.until(async () => (await ask('game', { id: tidal.id })).about, 60000, 'Wikipedia'); d = await ask('game', { id: tidal.id }); P.same([d.year, d.source, d.genres.length], ['1998', 'Wikipedia', 1], 'from Wikipedia');
  // Not found: said once, not asked again.
  const fathom = find('Fathom'); await inv('online_look', { ids: [fathom.id], front: true }); await P.until(async () => (await ask('game', { id: fathom.id })).information.online.value[0] === 'Not found', 60000);
  const unknown = await ask('game', { id: fathom.id }); P.same([unknown.look, unknown.about ?? null, unknown.information.pictures], [false, null, ['Nothing was found online. Look for it by another name, or choose your own pictures.']], 'not found is quiet');
  // A picture that is none is left out; the texts stay.
  const open = find('Open Circuit'), was = open.cover; await inv('online_look', { ids: [open.id], front: true }); await P.until(async () => (await ask('game', { id: open.id })).about, 60000); P.same([(await ask('game', { id: open.id })).cover, (await ask('game', { id: open.id })).hero], [was, open.hero], 'a page in place of a picture is left out');
  // The ways a service fails: a short word, and the app goes on.
  for (const [name, code] of [['Broken Service', 'online'], ['Cut Service', 'online'], ['Huge Service', 'online'], ['Moved Service', 'online'], ['Slow Service', 'online-slow'], ['Silent Service', 'online']]) await refused(inv('online_search', { id: bay.id, text: name }), code, name);
  P.same((await inv('online_search', { id: bay.id, text: 'Nonsense Service' })).choices, [], 'nonsense gives nothing'); P.same((await ask('game', { id: bay.id })).year, '2023', 'what was known stays');
  // Another result, by hand, then none, then back.
  const r = await inv('online_search', { id: bay.id, text: 'Coast' }); P.same(r.choices.map(c => c.title), ['Coast Runner'], 'results by another name, no soundtrack'); await inv('online_pick', { id: bay.id, choice: r.choices[0] }); d = await ask('game', { id: bay.id }); P.same([d.title, d.year, d.information.online.value[1]], ['Coast Runner', '2019', 'Coast Runner'], 'chosen by hand'); d = await ask('online.none', { id: bay.id }); P.same([d.title ?? null, d.cover, d.look, d.mark], [null, false, false, true], 'none: its own icon again');
  await goTo('Lamp Keeper'); await P.press('x'); await P.until(() => document.querySelector('.detail')); document.querySelector('.detail [data-id=look]').click(); await P.until(() => document.querySelector('.shell [data-id=online]')); document.querySelector('.shell [data-id=online]').click(); await P.until(() => document.querySelector('.sheet [data-id=c0]'), 30000); document.querySelector('.sheet [data-id=c0]').click(); await P.until(() => !document.querySelector('.sheet') && document.querySelector('.shell'), 30000, 'chosen on the page'); P.same((await ask('game', { id: bay.id })).title, 'Lamp Keeper', 'the right one'); while (oort.layers.length > 1) await P.press('b');
  // Wikipedia asks to be left alone: the store still answers, and Wikipedia is not asked again for a while.
  P.same((await inv('online_search', { id: bay.id, text: 'Busy Wiki' })).choices, [], 'a busy Wikipedia is no error'); P.same((await inv('online_search', { id: bay.id, text: 'Coast' })).choices.map(c => c.title), ['Coast Runner'], 'the store still answers'); P.same((await inv('online_search', { id: bay.id, text: 'Tidal Works' })).choices, [], 'and Wikipedia is left alone');
  // What went out: names, numbers, a language. Nothing of this computer.
  if (window.oortHost) { const log = await sent(); P.ok(log.length > 10, log.length + ' questions'); const all = JSON.stringify(log).toLowerCase(); for (const word of ['program', 'users', 'appdata', 'oort-run', 'lb_x64', 'recomp', '.exe', 'library.json']) P.ok(!all.includes(word), 'never in a question: ' + word); const me = 'OortNX/' + document.querySelector('html').dataset.version, wiki = l => /(^|\.)(wikipedia|wikidata)\.org$/.test(l.host); P.same([...new Set(log.filter(l => !wiki(l)).map(l => l.agent))], [me], 'it says what it is'); P.same([...new Set(log.filter(wiki).map(l => l.agent))], [`${me} (${window.SYSTEM === 'windows' ? 'Windows' : 'macOS'}; +https://github.com/sofianbll/oort-nx)`], 'and to Wikipedia and Wikidata, the project’s page, as on the Mac'); P.same(log.some(l => l.cookie || l.referer || l.language), false, 'no cookie, no page, no list of languages'); }
  // Settings: off, cleared.
  const integrations = await P.integrations();
  integrations.querySelector('[data-id="online"]').click();
  const online = await P.until(() => document.querySelector('[data-screen="integrations.online"]'));
  await P.shot('89-settings'); online.querySelector('[data-id="verify.clear"]').click();
  await P.until(() => document.querySelector('.dialog')); await P.press('right'); await P.press('a');
  await P.until(() => !online.querySelector('[data-id="verify.clear"]'), 5000, 'cleared');
  await P.say('busy when clear disappears:', online.hasAttribute('aria-busy'));
  await P.until(() => !online.hasAttribute('aria-busy'), 5000, 'clear completed; next action available');
  online.querySelector('[data-id="link.switch"]').click();
  await P.until(async () => !(await ask('online')).on, 5000, 'off');
  while (oort.layers.length > 1) await P.press('b'); await P.wait(800);
  P.same((await ask('game', { id: bay.id })).about ?? null, null, 'nothing is left of it'); P.same(oort.library.games.some(g => g.look), false, 'and nothing is looked for');
});
