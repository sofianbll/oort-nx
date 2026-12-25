/* Every screen, by the keyboard, with a picture of each. */
probe(async P => {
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
  await P.press('x'); await P.until(() => document.querySelector('.detail')); await P.wait(300); await P.shot('05-detail');
  await P.press('b'); await P.until(() => oort.layers.length === 1); P.ok(document.activeElement.matches('.tile'), 'the focus is back on its tile');
  // Grid.
  await P.press('view'); await P.until(() => document.querySelector('.grid')); await P.wait(300); await P.shot('06-grid'); await P.press('right', 3); await P.press('down', 1); await P.shot('07-grid-moved');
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
  await P.press('b'); P.same(P.id(), 'sub-look', 'B comes back to its row'); await P.press('b'); await P.press('b'); await P.until(() => document.querySelector('.dialog')); await P.shot('13-save'); await P.press('right', 1); await P.press('a'); await P.until(() => oort.layers.length === 1);
  P.same(getComputedStyle(document.documentElement).getPropertyValue('--zoom'), zoom0, 'discarding puts the size back');
  await P.settings(); for (const [i, n] of [[2, 'sound'], [3, 'controllers'], [4, 'account'], [5, 'home'], [7, 'integrations'], [8, 'about']]) { document.querySelectorAll('.side button')[i].click(); await P.wait(250); await P.shot('14-' + n); }
  await P.press('b'); while (oort.layers.length > 1) await P.press('b');
  // Adding.
  await P.press('lt'); await P.press('a'); await P.until(() => document.querySelector('.sheet')); await P.shot('16-add'); document.querySelector('.sheet [data-id=program]').click(); await P.until(() => document.querySelector('.sheet [data-id=browse]')); if (window.HEADLESS) await P.shot('17-program'); /* elsewhere, the names are the machine's */ while (oort.layers.length > 1) await P.press('b');
  // The file picker: the places, the folder, its keys; the same by buttons and by keys.
  const word = (f, e) => document.documentElement.lang === 'fr' ? f : e, zone = s => !!document.activeElement.closest(s), list = () => [...document.querySelectorAll('.files .list .row')];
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
  await goTo('Damaged'); await P.shot('18-damaged'); await goTo('Lunar Observatory'); await P.key('ArrowDown'); await P.press('right'); await P.press('a'); await P.until(() => document.querySelector('.shell')); await P.press('down'); await P.shot('19-game-options'); await P.press('b');
  // Nothing on the page is cut or leaves the window.
  P.ok(document.documentElement.scrollWidth <= innerWidth, 'nothing leaves the window');
});
