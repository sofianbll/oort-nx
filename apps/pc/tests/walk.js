/* Every screen, by the keyboard, with a picture of each. */
probe(async P => {
  const word = (a, b) => document.documentElement.lang === 'fr' ? a : b;
  if (!(await oort.ask('folders')).folders.length) {
    await P.shot('00-empty');
    P.same(P.id(), 'add', 'the empty library focuses Add game');
    await P.press('a'); await P.until(() => document.querySelector('.sheet [data-id=folder]'));
    document.querySelector('.sheet [data-id=folder]').focus(); await P.press('a'); await P.until(() => oort.layers.length === 3); await P.shot('01-picker');
    await P.press('menu'); P.same(oort.layers.length, 2, '+ closes the picker'); await P.press('b');
    await oort.ask('folders.add', { path: RUN + '/games' });
  }
  dispatchEvent(new Event('focus')); await P.until(() => document.querySelectorAll('.shelf .tile').length > 10);
  const first = P.id(); P.ok(document.activeElement.matches('.shelf .tile'), 'the shelf has the focus');
  await P.shot('02-shelf');
  await P.key('ArrowRight'); P.ok(P.id() !== first, 'right moves');
  await P.press('rt'); await P.press('lt'); P.same(P.id(), 'add', 'the ends');
  // To the game with files to choose.
  const goTo = async name => { const g = oort.library.games.find(g => g.name === name), i = oort.library.games.indexOf(g) + 1; await P.press('lt'); for (let k = 0; k < i; k++) { oort.act('right'); await P.wait(25); } await P.wait(200); P.same(P.id(), g.id, 'on ' + name); return g; };
  await goTo('Lunar Observatory'); await P.shot('03-needs-files');
  await P.key('ArrowDown'); P.same(P.id(), 'primary', 'down reaches the keys'); await P.shot('04-key-focus');
  await P.press('right'); P.same(P.id(), 'options', 'options'); await P.press('right'); P.same(P.id(), 'heart', 'heart'); await P.press('a');
  const lunar = () => oort.library.games.find(g => g.name === 'Lunar Observatory');
  await P.until(() => lunar().favorite, 5000, 'favorite kept');
  P.ok(lunar().favorite, 'favorite kept'); P.same(P.id(), 'heart', 'the focus stays on the heart');
  await P.press('b'); P.ok(document.activeElement.matches('.tile'), 'B comes back to the shelf');
  if (window.HEADLESS) {
    const core = window.__TAURI__.core, invoke = core.invoke;
    let release;
    const held = new Promise(resolve => { release = resolve; });
    core.invoke = async (name, args) => {
      if (name === 'core' && args.method === 'game.favorite') await held;
      return invoke(name, args);
    };
    try {
      await P.key('ArrowDown'); await P.press('right', 2); P.same(P.id(), 'heart', 'favorite before Back');
      await P.press('a'); await P.press('b');
      release();
      await P.until(() => !lunar().favorite, 5000, 'the delayed change is saved');
      P.same(P.id(), lunar().id, 'a delayed favorite does not steal focus from the tile');
    } finally { release(); core.invoke = invoke; }
  } else {
    // The installed app's answers cannot be held back: taken off all the same, so that what follows starts from one state.
    await P.key('ArrowDown'); await P.press('right', 2); P.same(P.id(), 'heart', 'the heart again'); await P.press('a');
    await P.until(() => !lunar().favorite, 5000, 'taken off'); await P.press('b');
  }
  // Before the first game played: one number says so, wherever the numbers are.
  const never = [[word('Temps de jeu', 'Playtime'), word('Pas encore joué', 'Not played yet')], [word('Type', 'Kind'), word('Recompilation', 'Recompilation')]];
  P.same(P.stats('.info'), never, 'the library: not played yet, said once');
  const page = async name => { await goTo(name); await P.press('x'); await P.until(() => document.querySelector('.detail')); await P.wait(300); return document.querySelector('.detail > .in'); };
  const leave = async () => { await P.press('b'); await P.until(() => oort.layers.length === 1); };
  const facts = () => [...document.querySelectorAll('.detail .facts > div')].map(e => [e.children[0].textContent, e.children[1].textContent]);
  let inside = await page('Lunar Observatory'); await P.shot('05-detail');
  P.same(P.stats('.detail'), never, 'its page: not played yet, said once');
  // The Mac's page: the name on a line 296 units down, then the keys, the state, the numbers, the description.
  const u = Math.min(innerWidth / 1920, innerHeight / 1080), box = s => inside.querySelector(s).getBoundingClientRect(), near = (a, b, what) => P.ok(Math.abs(a - b) <= 1.5, `${what}: ${a.toFixed(1)} for ${b.toFixed(1)}`);
  near(box('h1').left, 110 * u, 'the page starts where the Mac’s does'); near(box('h1').bottom, 296 * u, 'the name sits on the Mac’s line');
  near(box('.keys').top - box('h1').bottom, 26 * u, 'the keys under the name'); near(box('.keys .key').height, Math.max(40, 52 * u), 'the height of a key');
  near(box('.state').top - box('.keys').bottom, 12 * u, 'the state right under the keys'); near(box('.stats').top - box('.state').bottom, 28 * u, 'then the numbers');
  near(box('.about').top - box('.stats').bottom, 20 * u, 'then the description');
  P.same(P.text('.detail .about'), word('Aucune description pour ce jeu pour le moment.', 'No description for this game yet.'), 'no description: it says so');
  P.same([...inside.querySelectorAll('h2')].map(e => e.textContent), [word('Détails', 'Details'), word('Fichiers', 'Files'), word('Projet', 'Project')], 'the parts of the page');
  // Saves, then mods: what the game declares, and no more.
  P.same(facts().filter(([a]) => /auvegarde|aves|mods/i.test(a)), [[word('Sauvegardes', 'Saves'), word('Dans le jeu', 'In the game')]], 'the saves are the game’s');
  const mods = () => document.querySelector('.detail [data-id=mods]'), said = () => [mods()?.querySelector('.what').textContent, mods()?.querySelector('.value:not(:has(.icon))')?.textContent ?? '', mods()?.getAttribute('aria-disabled')];
  P.same(said(), ['Mods', word('Cette source ne gère pas les mods', 'This source does not support mods'), 'true'], 'a game that declares no mods folder');
  await leave(); P.ok(document.activeElement.matches('.tile'), 'the focus is back on its tile');
  const inGame = path => (facts().find(([a]) => a === word('Installé dans', 'Installed in'))[1] + '/' + path).replaceAll('/', window.SYSTEM === 'windows' ? '\\' : '/'), open = word('Ouvrir le dossier des mods', 'Open mods folder');
  await page('Coast Runner'); P.same(said(), [open + inGame('mods'), '', null], 'the mods folder, with its path');
  if (window.HEADLESS) { await P.host('did'); mods().focus(); await P.press('a'); P.same((await P.host('did')).filter(x => x[0] === 'open_folder').map(x => x[1].name), ['mods'], 'A opens it'); }
  mods().focus(); await P.shot('05-mods'); await leave();
  await page('Tidal Works'); P.same(said(), [open + inGame('recompdata/mods'), word('Ce dossier n’existe pas encore.', 'This folder does not exist yet.'), 'true'], 'a mods folder that is not there yet');
  mods().focus(); await P.shot('05-mods-missing'); await leave();
  await page('Damaged'); P.same(mods(), null, 'a manifest that cannot be read: nothing is said of its mods'); await leave();
  if (window.HEADLESS) {
    // The Mac's order: the platform last, here the kind.
    const core = window.__TAURI__.core, invoke = core.invoke;
    core.invoke = async (name, args) => { const out = await invoke(name, args); return args?.method === 'game' ? { ...out, year: '2019', last: 1.7e9, seconds: 600 } : out; };
    try { await page('Coast Runner'); P.same(P.stats('.detail').map(([label]) => label), [word('Temps de jeu', 'Playtime'), word('Dernière partie', 'Last played'), word('Date de sortie', 'Release date'), word('Type', 'Kind')], 'the numbers, in the Mac’s order'); await leave(); }
    finally { core.invoke = invoke; }
  }
  await goTo('Lunar Observatory');
  // Grid.
  await P.press('view'); await P.until(() => document.querySelector('.grid')); await P.wait(300); P.same(P.stats('.gridinfo'), never, 'the grid: not played yet, said once'); await P.shot('06-grid'); await P.press('right', 3); await P.press('down', 1); await P.shot('07-grid-moved');
  P.ok(document.activeElement.matches('.grid .tile'), 'the grid moves'); await P.press('view');
  // Search.
  await P.press('y'); await P.until(() => document.querySelector('.find input')); P.ok(document.activeElement.matches('input'), 'search is ready to type');
  const q = document.querySelector('.find input'); q.value = 'harb'; q.dispatchEvent(new Event('input')); await P.until(() => document.querySelectorAll('.found .tile').length === 2); await P.shot('08-search');
  await P.press('b');
  // Sort and filter: beside the tabs and on the right stick. A choice applies at once, and the panel stays.
  P.same([...document.querySelectorAll('.tabs [role=tab]')].map(e => e.textContent), [word('Tous les jeux', 'All games'), word('Installés', 'Installed'), word('Favoris', 'Favorites')], 'three tabs');
  const sift = () => document.querySelector('.top .sift'), panel = () => document.querySelector('.aside > .col'), place = (e = panel()) => e.getBoundingClientRect(), choice = id => document.querySelector(`.aside [data-id="${id}"]`);
  P.ok(sift() && place(sift()).left >= place(document.querySelector('.tabs')).right && place(sift()).right <= innerWidth, 'its key is beside the tabs'); P.same([sift()?.getAttribute('aria-label'), sift()?.textContent.length], [word('Trier et filtrer', 'Sort and filter'), 1], 'named, and only its icon while nothing is hidden');
  sift().click(); await P.until(panel); await P.wait(200);
  P.same([P.text('.aside h1'), ...[...document.querySelectorAll('.aside h2')].map(e => e.textContent)], [word('Trier et filtrer', 'Sort and filter'), word('Trier les jeux', 'Sort games'), word('Jeux affichés', 'Games shown')], 'the panel and its two parts');
  P.same([...document.querySelectorAll('.aside .row')].map(e => e.dataset.id), ['recent', 'name', 'added', 'playtime', 'All games', 'Not played yet', 'Already played'], 'what it offers');
  const atEdge = what => { P.ok(Math.abs(place().right - innerWidth) < 1 && place().top <= 0 && place().bottom >= innerHeight && place().left > innerWidth * .4, `${what}: a panel at the right edge`); P.ok(!oort.layers[0].el.hidden && oort.layers[0].el.inert, `${what}: the library stays in view, out of reach`); };
  atEdge('Sort and filter'); P.same(P.id(), 'recent', 'on the sort in use'); await P.shot('09-sort');
  const chosen = () => [...document.querySelectorAll('.aside [aria-checked=true]')].map(e => e.dataset.id), names = () => oort.library.games.map(g => g.name);
  await P.press('down'); await P.press('a'); await P.until(() => chosen().includes('name')); P.same([P.id(), oort.layers.length, names()[0]], ['name', 2, 'Amber Station'], 'sorted at once, the panel still open');
  const every = names().length; await P.press('down', 5); await P.press('a'); await P.until(() => names().length === 0, 4000, 'only what was played');
  P.same([chosen(), oort.layers.length, sift().textContent.slice(1)], [['name', 'Already played'], 2, word('Déjà joués', 'Already played')], 'filtered at once, and the key says so');
  // Chosen while the list still slides: the panel is drawn again, and the row is in view all the same.
  await P.press('up', 6); await P.wait(400); for (let k = 0; k < 6; k++) oort.act('down'); oort.act('a'); await P.wait(600); const row = place(document.activeElement), rowsBox = document.querySelector('.aside .list'); P.ok(P.id() === 'Already played' && row.top >= place(rowsBox).top - 1 && row.bottom <= place(rowsBox).bottom - parseFloat(getComputedStyle(rowsBox).paddingBottom) + 1, 'a quick choice at the end of the panel stays in view'); await P.shot('09-filter');
  await P.press('b'); P.same(oort.layers.length, 1, 'B closes it');
  const nothing = word('Aucun jeu dans Déjà joués', 'No games in Already played'); P.same([P.text('.info h1'), P.id()], [nothing, 'add'], 'no game kept: the library says why, on Add game'); await P.shot('09-nothing');
  await P.press('view'); await P.until(() => document.querySelector('.empty')); P.same(P.text('.empty h1'), nothing, 'the grid says the same'); await P.press('view'); await P.until(() => document.querySelector('.shelf'));
  await P.press('rs'); await P.until(panel); choice('Not played yet').click(); await P.until(() => names().length === every, 4000, 'none was played'); choice('All games').click(); await P.until(() => chosen().includes('All games')); choice('recent').click(); await P.until(() => chosen().includes('recent')); await P.press('rs'); P.same(oort.layers.length, 1, 'the right stick closes it too');
  // Settings, two levels.
  await P.settings(); await P.shot('10-settings');
  const zoom0 = getComputedStyle(document.documentElement).getPropertyValue('--zoom');
  await P.press('down'); P.same(document.querySelector('.col h1').textContent, document.documentElement.lang === 'fr' ? 'Apparence' : 'Appearance', 'the side list turns the page');
  await P.press('right'); P.same(P.id(), 'colorThemeID', 'right enters the rows'); await P.press('down'); P.same(P.id(), 'interfaceZoom', 'the size'); await P.press('right', 2);
  P.ok(getComputedStyle(document.documentElement).getPropertyValue('--zoom') !== zoom0, 'the size is tried at once'); P.ok(document.querySelector('.draft'), 'the draft bar shows'); await P.shot('11-appearance-draft');
  await P.press('down'); await P.press('a'); await P.until(() => document.querySelector('.col h1').textContent === (document.documentElement.lang === 'fr' ? 'Avancé' : 'Advanced')); P.ok(document.activeElement.closest('.list'), 'the second level has the focus'); await P.shot('12-second-level');
  await P.press('b'); P.same(P.id(), 'sub-look', 'B comes back to its row'); await P.press('b'); await P.press('b'); await P.until(() => document.querySelector('.dialog')); await P.wait(200);
  P.question(document.querySelector('[role=alertdialog]'), [word('Quitter sans enregistrer', 'Leave without saving'), word('Continuer les modifications', 'Keep editing'), word('Enregistrer', 'Save')], word('Enregistrer', 'Save'), word('Continuer les modifications', 'Keep editing'), 'Settings not saved'); await P.shot('13-save'); await P.press('left', 2); await P.press('a'); await P.until(() => oort.layers.length === 1);
  P.same(getComputedStyle(document.documentElement).getPropertyValue('--zoom'), zoom0, 'discarding puts the size back');
  await P.settings(); for (const [i, n] of [[2, 'sound'], [3, 'controllers'], [4, 'account'], [5, 'home'], [7, 'integrations'], [8, 'about']]) { document.querySelectorAll('.side button')[i].click(); await P.wait(250); await P.shot('14-' + n); }
  await P.press('b'); while (oort.layers.length > 1) await P.press('b');
  // Adding.
  await P.press('lt'); await P.press('a'); await P.until(() => document.querySelector('.sheet')); await P.shot('16-add'); document.querySelector('.sheet [data-id=program]').click(); await P.until(() => document.querySelector('.sheet [data-id=browse]')); if (window.HEADLESS) await P.shot('17-program'); /* elsewhere, the names are the machine's */ while (oort.layers.length > 1) await P.press('b');
  // The file picker: the places, the folder, its keys; the same by buttons and by keys.
  {
  const zone = s => !!document.activeElement.closest(s), list = () => [...document.querySelectorAll('.files .list .row')];
  const toPicker = async () => { while (oort.layers.length > 1) await P.press('b'); await P.press('lt'); await P.press('a'); await P.until(() => document.querySelector('.sheet [data-id=program]')); document.querySelector('.sheet [data-id=program]').click(); await P.until(() => document.querySelector('.sheet [data-id=browse]')); document.querySelector('.sheet [data-id=browse]').click(); await P.until(() => document.querySelector('.places .row') && document.querySelector('.files .list').childElementCount); };
  await toPicker(); P.ok(document.querySelectorAll('.places .row').length > 1, 'the places of this computer: ' + [...document.querySelectorAll('.places .row')].map(r => r.textContent).join(', '));
  await P.browse(RUN + '/games'); const child = await P.until(() => list().find(r => r.querySelector('.what').firstChild.textContent === 'CoastRunner')), left = child.dataset.id;
  child.focus(); await P.press('a'); await P.until(() => !list().some(r => r.dataset.id === left)); P.ok(zone('.list'), 'a folder opens on its first line'); await P.press('b'); await P.until(() => P.id() === left, 4000, 'B goes up, to the folder that was left');
  await P.key('ArrowLeft'); P.ok(zone('.places'), 'left, to the places'); await P.key('ArrowRight'); P.same(P.id(), left, 'right, back to the same line');
  await P.press('rt'); P.same(P.id(), list().at(-1).dataset.id, 'the last line'); await P.press('down'); P.ok(zone('.tools'), 'down, to the keys below'); await P.press('up'); P.same(P.id(), list().at(-1).dataset.id, 'and up again');
  await P.press('lt'); await P.press('up'); P.ok(zone('.where'), 'up, to the keys above'); await P.press('down'); P.same(P.id(), list()[0].dataset.id, 'and down again');
  const every = list().length; await P.key('y'); P.ok(document.activeElement.matches('.files input'), 'Y is ready to type'); P.ok(![...document.querySelectorAll('#hints .hint')].some(x => x.textContent.includes(word('Rechercher', 'Search'))), 'where Y writes, it is not said to search'); const typed = document.activeElement; typed.value = 'COÂST'; typed.dispatchEvent(new Event('input')); await P.until(() => list().length && list().length < every, 4000, 'the names that match'); P.ok(list().every(r => /coast/i.test(r.textContent)), 'no accent and no capital count'); await P.shot('17-picker-search');
  await P.key('Enter'); await P.until(() => zone('.list'), 4000, 'Enter goes to what was found'); await P.press('b'); await P.until(() => list().length === every && !document.querySelector('.files .field'), 4000, 'B leaves the search, not the folder');
  const secret = () => P.text('.files [data-id=hidden]'); document.querySelector('.files [data-id=hidden]').click(); await P.until(() => secret() === word('Masquer les fichiers cachés', 'Hide hidden files')); P.same(P.id(), 'hidden', 'the key keeps the focus'); await P.press('up'); list().find(r => r.dataset.id === left).click(); await P.until(() => !list().some(r => r.dataset.id === left)); P.same(secret(), word('Masquer les fichiers cachés', 'Hide hidden files'), 'the choice lasts while the page is open'); await P.press('b'); await P.until(() => P.id() === left);
  if (window.HEADLESS) {
    await P.host('did'); document.querySelector('.files [data-id=show]').click(); await P.wait(200); P.same((await P.host('did')).filter(x => x[0] === 'show_folder'), [['show_folder', { path: left.slice(0, left.lastIndexOf('/')) }]], 'the system’s window opens on this folder');
    document.activeElement.closest('.files').querySelector(`[data-id="${CSS.escape(left)}"]`).focus(); dispatchEvent(new Event('focus')); await P.wait(300); P.same([P.id(), oort.layers.length], [left, 4], 'back from it, the same place');
    // What a folder says when it shows nothing, and the way out of each; more names than the page shows.
    const core = window.__TAURI__.core, invoke = core.invoke; let reply = null;
    core.invoke = async (name, args) => { const real = await invoke(name, args); return reply && name === 'core' && args.method === 'files' && args.params.path === left ? { ...real, entries: [], ...reply } : real; };
    try {
      for (const [tag, answer, says] of [['empty', { empty: true }, word('Ce dossier est vide.', 'This folder is empty.')], ['closed', { problem: 'folder-closed' }, word('Oort NX ne peut pas ouvrir ce dossier.', 'Oort NX cannot open this folder.')], ['drive', { problem: 'drive-missing' }, word('Ce disque n’est plus là.', 'This drive is no longer there.')]]) {
        reply = answer; list().find(r => r.dataset.id === left).click(); await P.until(() => P.text('.files .list .say') === says, 4000, says); P.same(P.id(), 'out', 'its way out has the focus'); await P.shot('17-picker-' + tag); await P.press('a'); await P.until(() => P.id() === left, 4000, 'and leads back');
      }
      reply = { limit: 4000, entries: [{ name: 'one', path: '/one', folder: true }] }; list().find(r => r.dataset.id === left).click(); await P.until(() => /4.?000/.test(P.text('.files .list .say') ?? ''), 4000, 'the page says it does not show every name'); await P.press('b'); await P.until(() => P.id() === left);
    } finally { core.invoke = invoke; }
    // By the controller alone: the keys to type come up, and leave the room to the names once done.
    P.pad(); await P.wait(350); await P.button(3); await P.until(() => document.querySelector('.files .keyboard')); for (const c of 'coast') { document.querySelector(`.files .keyboard [data-id=k${c.charCodeAt(0)}]`).focus(); await P.button(0); } await P.until(() => list().length && list().length < every); await P.shot('17-picker-keys'); document.querySelector('.files .keyboard [data-id=ok]').focus(); await P.button(0); await P.until(() => zone('.list') && !document.querySelector('.files .keyboard'), 4000, 'Done goes to what was found'); await P.button(1); await P.until(() => !document.querySelector('.files .field')); window.PAD = null; await P.wait(600);
  }
  document.querySelector('.files [data-id=cancel]').click(); await P.until(() => !document.querySelector('.files'), 4000, 'Cancel closes it'); while (oort.layers.length > 1) await P.press('b');
  if (window.HEADLESS) {
    const core = window.__TAURI__.core, invoke = core.invoke, field = () => document.querySelector('.files .field'), named = n => list().find(r => r.querySelector('.what').firstChild.textContent === n); let reply = null, hold = null;
    core.invoke = async (name, args) => { const real = await invoke(name, args); if (name !== 'core' || args.method !== 'files') return real; if (hold) await hold; return { ...real, ...reply?.(args.params) }; };
    const slow = () => { let go; hold = new Promise(r => { go = r; }); return () => { hold = null; go(); }; };
    const toFolder = async () => { while (oort.layers.length > 1) document.querySelector('.layer:not([inert]) [data-id=cancel]')?.click() ?? await P.press('b'); await P.key('n', { ctrlKey: true }); await P.until(() => document.querySelector('.sheet [data-id=folder]')); document.querySelector('.sheet [data-id=folder]').click(); await P.until(() => document.querySelector('.files .list').childElementCount); };
    try {
      // As Windows opens it: the drives are no folder, so there is nothing to search.
      reply = p => p.path ? {} : { path: '', parent: null, shown: undefined, empty: undefined, entries: ['C', 'D'].map(d => ({ name: d + ':\\', path: d + ':/', folder: true })) };
      await toPicker(); P.same(list().length, 2, 'the drives'); P.ok(!document.querySelector('.files [data-id=find]') && ![...document.querySelectorAll('#hints .hint')].some(x => x.textContent.includes(word('Rechercher', 'Search'))), 'a list of drives offers no search');
      await P.shot('17-picker-drives'); await P.key('f', { ctrlKey: true }); await P.press('y'); P.ok(!field(), 'and neither Ctrl F nor Y opens one');
      // A folder that takes its time says so, then shows.
      reply = null; while (oort.layers.length > 1) await P.press('b'); const go = slow(), opened = toPicker(); await P.until(() => P.text('.files .list .say') === word('Lecture du dossier…', 'Reading folder…'), 4000, 'a slow folder says it is being read'); await P.shot('17-picker-reading'); go(); await opened; await P.until(() => P.text('.files .list .say') !== word('Lecture du dossier…', 'Reading folder…'), 4000, 'then shows what it holds');
      // Two presses on a slow folder: the second one counts.
      await P.browse(RUN + '/games'); await P.until(() => named('CoastRunner')); const plain = secret(), read = slow(), other = () => document.querySelector('.files [data-id=hidden]').click(); other(); await P.wait(120); other(); await P.wait(120); read(); await P.wait(400); P.same([secret(), list().some(r => r.matches('.dim'))], [plain, false], 'hidden files shown, then hidden again');
      // Back from the system's window by a click: it is not lost when the folder is read again during the press.
      const place = () => P.text('.files .where .sub'), was = place(), [x, y] = P.at(named('CoastRunner')); const look = slow(); dispatchEvent(new Event('focus')); await P.host('down', x, y); look(); await P.wait(200); await P.host('up', x, y); await P.until(() => place() !== was, 3000, 'the click that comes back opens the folder'); await P.press('b'); await P.until(() => named('CoastRunner'));
      reply = p => p.path === left ? { entries: [{ name: 'small.iso', path: '/small.iso', folder: false, size: 512 }], limit: undefined } : {}; named('CoastRunner').click(); await P.until(() => named('small.iso')); P.ok(/ISO · 1.(ko|kB)$/.test(named('small.iso').querySelector('small').textContent), 'a small file: ' + named('small.iso').querySelector('small').textContent); reply = null;
      // A folder of games: down leads to its choice, and a line under the pointer does not take the keys from the search.
      await toFolder(); await P.press('down'); P.same(P.id(), 'this', 'down, to Choose this folder');
      await P.browse(RUN + '/games'); await P.until(() => named('CoastRunner')); const before = oort.library.folders; oort.hand.down({ pointerType: 'mouse' }); document.querySelector('.files [data-id=find]').click(); await P.until(() => document.activeElement.matches('.files input'));
      named('CoastRunner').dispatchEvent(new MouseEvent('mouseover', { bubbles: true, movementX: 6, movementY: 2 })); await P.host('key', 88); await P.wait(400); P.same([field()?.querySelector('input').value, oort.library.folders], ['x', before], 'a letter typed over a line goes to the search');
    } finally { core.invoke = invoke; }
    while (oort.layers.length > 1) document.querySelector('.layer:not([inert]) [data-id=cancel]')?.click() ?? await P.press('b');
  }
  }
  await goTo('Damaged'); await P.shot('18-damaged'); await goTo('Lunar Observatory'); await P.key('ArrowDown'); await P.press('right'); await P.press('a'); await P.until(panel); await P.wait(200);
  // Options: the short panel beside its game, then everything on two levels. Nothing the page offered before is lost.
  const says = () => P.text('.layer:not([inert]) .help'), rows = () => [...document.querySelectorAll('.layer:not([inert]) .list [data-id]')], ids = () => rows().map(e => e.dataset.id);
  P.same([P.text('.aside h1'), ids()], ['Lunar Observatory', ['play', 'files', 'fav', 'all']], 'a game’s options: the few that serve'); atEdge('Options');
  P.same([P.id(), says()], ['play', word('Choisis d’abord les fichiers dont ce jeu a besoin.', 'Choose the files this game needs first.')], 'why it cannot be played yet, on the help line'); await P.shot('19-game-options');
  await P.press('down', 2); P.same(says(), word('Dans ton onglet Favoris.', 'On your Favorites tab.'), 'the help follows the row');
  const under = () => document.querySelector('.info [data-id=heart] .icon')?.textContent, heart = under(); P.same(lunar().favorite, false, 'not a favorite yet'); await P.press('a'); await P.until(() => under() !== heart, 4000, 'the library behind follows'); P.same([P.id(), lunar().favorite], ['fav', true], 'a favorite, and the row keeps the focus'); await P.press('a'); await P.until(() => under() === heart);
  const everything = async (id, extra) => {
    const d = await oort.ask('game', { id }), want = ['play', 'fav', 'open', 'pic-cover', 'pic-icon', 'pic-hero', 'pic-logo', 'online', ...(d.actions || []).map(a => 'do-' + a.id), ...(d.settings || []).map(s => 's-' + s.id), ...extra], seen = [];
    await P.until(() => document.querySelector('[data-id=all]')); document.querySelector('.aside [data-id=all]').focus(); await P.press('a'); await P.until(() => document.querySelector('.shell')); await P.wait(200);
    const pages = [...document.querySelectorAll('.side button')].map(e => [e.dataset.id, e.textContent.slice(1)]);
    for (const [page] of pages) {
      document.querySelector(`.side [data-id="${page}"]`).click(); await P.wait(150); seen.push(...ids());
      const card = document.querySelector('.shell .rows'), lines = [...card.children].map(e => e.getBoundingClientRect());
      P.ok(document.querySelectorAll('.shell .rows').length === 1 && lines.every((r, i) => !i || Math.abs(r.top - lines[i - 1].bottom) < 1), `${page}: one card, its rows touching`);
      if (page !== pages[0][0]) await P.shot('19-all-' + page);
    }
    P.same([...seen].sort(), [...want].sort(), d.name + ': nothing is lost, nothing twice');
    return { pages: pages.map(x => x[1]), last: seen.at(-1) };
  };
  const lunarPages = await everything(lunar().id, ['files']);
  P.same(lunarPages.pages, [word('Général', 'General'), word('Image', 'Picture'), word('Commandes', 'Controls'), word('Fiche et images', 'Details and artwork'), word('Fichiers', 'Files')], 'its pages, in the Mac’s order');
  // A path and a state stay on their row; what a row is for goes to the help line.
  const openRow = document.querySelector('.shell [data-id=open]'); openRow.focus(); P.ok(openRow.querySelector('small')?.textContent.endsWith('LunarObservatory'), 'the folder is on its row'); document.querySelector('.shell [data-id="do-logs"]').focus(); P.same([says(), !!document.activeElement.querySelector('small')], ['What the game wrote.', false], 'the help is below, not on the row');
  const line = document.querySelector('.shell .help').getBoundingClientRect(), list = document.querySelector('.shell .list').getBoundingClientRect(); P.ok(line.top >= list.bottom && line.bottom <= document.querySelector('#hints .hint').getBoundingClientRect().top + 1, 'the help line is under the card, above the buttons');
  await P.press('b'); P.ok(document.activeElement.closest('.side'), 'B: back to the pages'); await P.press('b'); P.same([P.id(), oort.layers.length], ['all', 2], 'B: back to the panel'); await P.press('b'); P.same([P.id(), oort.layers.length], ['options', 1], 'B: back to the game');
  // Over the game's page: a page hides all that is under it, a panel shows the one it is over.
  const hidden = () => oort.layers.map(l => l.el.hidden);
  await page('Lunar Observatory'); document.querySelector('.detail [data-id=options]').focus(); await P.press('a'); await P.until(panel); P.same(hidden(), [true, false, false], 'the panel shows the game’s page, not the library');
  document.querySelector('.aside [data-id=all]').focus(); await P.press('a'); await P.until(() => document.querySelector('.shell')); P.same(hidden(), [true, true, true, false], 'All settings hides the panel and the pages under it');
  await P.press('b'); await P.until(() => oort.layers.length === 3); P.same([hidden(), P.id()], [[true, false, false], 'all'], 'B: the panel, and the game’s page behind it');
  await P.press('b'); await P.until(() => oort.layers.length === 2); P.same([hidden(), P.id()], [[true, false], 'options'], 'B: the game’s page'); await leave();
  await oort.ask('programs.add', { program: P.program(RUN + '/emulator'), name: 'Lamp Keeper' }); dispatchEvent(new Event('focus')); const lamp = await P.until(() => oort.library.games.find(g => g.name === 'Lamp Keeper')); await P.wait(200);
  await goTo('Lamp Keeper'); await P.press('menu'); await P.until(panel); P.same(ids(), ['play', 'relink', 'fav', 'all'], 'a program: its own line, no files to choose'); await P.shot('19-program');
  const program = await everything(lamp.id, ['relink', 'rename', 'remove']); P.same(program.last, 'remove', 'leaving the library comes last'); await P.shot('19-program-files');
  // Renamed there, the panel under it says the new name. Removed there, over its page, everything closes, and nothing is asked of a game that left (an error would fail this script).
  document.querySelector('.side [data-id=g-look]').click(); await P.wait(150); document.querySelector('.shell [data-id=rename]').click(); await P.until(() => document.querySelector('.typing input'));
  document.querySelector('.typing input').value = 'Harbor Light'; [...document.querySelectorAll('.typing .keys .key')].at(-1).click(); await P.until(() => P.text('.side p') === 'Harbor Light', 4000, 'renamed');
  while (oort.layers.length > 2) await P.press('b'); await P.wait(300); P.same([P.text('.aside h1'), document.querySelector('.aside').getAttribute('aria-label')], ['Harbor Light', 'Harbor Light'], 'the panel has the new name'); await P.shot('19-renamed');
  await P.press('b'); await P.press('x'); await P.until(() => document.querySelector('.detail [data-id=options]')); document.querySelector('.detail [data-id=options]').focus(); await P.press('a'); await P.until(panel);
  document.querySelector('.aside [data-id=all]').focus(); await P.press('a'); await P.until(() => document.querySelector('.shell')); document.querySelector('.side [data-id=g-place]').click(); await P.wait(150); document.querySelector('.shell [data-id=remove]').click(); await P.until(() => document.querySelector('[role=alertdialog]'));
  document.querySelector('[role=alertdialog] .key.danger').click(); await P.until(() => oort.layers.length === 1 && !oort.library.games.some(g => g.id === lamp.id), 20000, 'the program left'); await P.wait(500);
  // Nothing on the page is cut or leaves the window.
  P.ok(document.documentElement.scrollWidth <= innerWidth, 'nothing leaves the window');
});
