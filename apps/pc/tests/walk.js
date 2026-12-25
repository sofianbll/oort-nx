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
  // Sort.
  await P.press('rs'); await P.until(() => document.querySelector('.dialog')); await P.shot('09-sort'); await P.press('b');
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
  await P.press('lt'); await P.press('a'); await P.until(() => document.querySelector('.sheet')); await P.shot('16-add'); document.querySelector('.sheet [data-id=program]').click(); await P.until(() => document.querySelectorAll('.sheet').length > 1); await P.shot('17-program'); while (oort.layers.length > 1) await P.press('b');
  await goTo('Damaged'); await P.shot('18-damaged'); await goTo('Lunar Observatory'); await P.key('ArrowDown'); await P.press('right'); await P.press('a'); await P.until(() => document.querySelector('.shell')); await P.press('down'); await P.shot('19-game-options'); await P.press('b');
  // Nothing on the page is cut or leaves the window.
  P.ok(document.documentElement.scrollWidth <= innerWidth, 'nothing leaves the window');
});
