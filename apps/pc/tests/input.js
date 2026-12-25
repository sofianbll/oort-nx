/* Mouse, keyboard, controller and finger, each in turn (the audit's WIN-01 to 13), the menu, the controls. The mouse and
   the finger are the browser's own. HEADLESS says what the stand-in host was asked. */
probe(async P => {
  const { host } = P, ask = oort.ask, hint = () => document.querySelector('#hints').textContent, bar = () => [...document.querySelectorAll('#hints .hint')].map(e => e.textContent), home = async () => { while (oort.layers.length > 1) { await P.press(oort.layers.at(-1).menu ? 'home' : 'b'); } };
  const fr = document.documentElement.lang === 'fr', word = (a, b) => fr ? a : b, tile = n => document.querySelectorAll('.shelf .tile')[n], did = async () => window.HEADLESS ? await host('did') : [];
  if (!(await ask('folders')).folders.length) await ask('folders.add', { path: RUN + '/games' });
  dispatchEvent(new Event('focus')); await P.until(() => oort.library.games.length > 20); await P.wait(600);
  const move = async (x, y) => { for (let i = 1; i <= 6; i++) { await host('move', x - 30 + 5 * i, y); await P.wait(16); } await P.wait(80); };
  const byId = id => document.querySelector(`.shelf [data-id="${id}"]`);

  // WIN-01: the hints follow the last thing used, and a small knock on the mouse does not turn them.
  const [cx, cy] = [innerWidth * .6, innerHeight * .6];
  await host('move', cx, cy);
  await P.key('ArrowRight'); await P.key('ArrowRight'); await P.key('ArrowRight'); P.ok(hint().includes('⏎'), 'a key: the keyboard');
  P.pad(); await P.wait(300); await P.button(15); P.ok(hint().includes('View') && !hint().includes('⏎'), 'a button: the controller'); await P.shot('70-pad');
  // WIN-12
  P.same(getComputedStyle(document.activeElement).cursor, 'none', 'the pointer is out of sight');
  await host('move', cx + 2, cy); await P.wait(100); await host('move', cx + 3, cy + 1); await P.wait(100);
  P.same(document.documentElement.dataset.hand, 'pad', 'a knock is not a use');
  await move(cx, cy); P.same(document.documentElement.dataset.hand, 'mouse', 'a real movement is'); P.ok(hint().includes('⏎'), 'a mouse: the keyboard’s names'); P.ok(getComputedStyle(document.activeElement).cursor !== 'none', 'the pointer is back'); await P.shot('71-mouse');
  for (const style of ['playstation', 'automatic']) { await ask('settings.set', { id: 'buttonNames', value: style }); oort.apply((await ask('settings.save')).view); await P.key('ArrowRight'); P.ok(hint().includes('⏎'), style + ' names: the keyboard still shows its own'); }

  // WIN-04: over a tile, nothing moves; a click chooses, a click on the chosen one plays.
  await P.press('lt'); await P.press('right', 4); await P.wait(500);
  const was = P.id(), other = document.querySelectorAll('.shelf .tile')[+document.activeElement.dataset.i + 2] || tile(6);
  const target = [...document.querySelectorAll('.shelf .tile')].find(b => +b.dataset.i === +document.activeElement.dataset.i + 2), left = target.getBoundingClientRect().left;
  await move(...P.at(target)); await P.wait(500); P.same(P.id(), was, 'hovering does not choose'); P.ok(Math.abs(target.getBoundingClientRect().left - left) < 1, 'and nothing slides'); await P.shot('72-hover');
  await host('click', ...P.at(target)); await P.wait(500); P.same(P.id(), target.dataset.id, 'a click chooses'); P.same(oort.layers.length, 1, 'and does not play');
  // WIN-10: a right click opens the options of the game under it.
  const third = [...document.querySelectorAll('.shelf .tile')].find(b => +b.dataset.i === +document.activeElement.dataset.i + 1), name = oort.library.games.find(g => g.id === third.dataset.id).name;
  if (window.HEADLESS) {
    const [x, y] = P.at(third), point = { clientX: x, clientY: y, button: 2, bubbles: true, cancelable: true };
    // On Windows, native focus can move the shelf between pressing and dispatching the context menu.
    if (third.dispatchEvent(new MouseEvent('mousedown', point))) third.focus();
    await P.wait(500);
    document.elementFromPoint(x, y).dispatchEvent(new MouseEvent('contextmenu', point));
    await P.until(() => document.querySelector('.aside')); P.same(P.text('.aside h1'), name, 'right press keeps its game even before the menu event'); await home();
    target.focus(); await P.wait(500);
  }
  await host('click', ...P.at(third), 'right'); await P.until(() => document.querySelector('.aside')); P.same(P.text('.aside h1'), name, 'a right click: the options of that game'); await P.shot('73-right-click'); await home();
  await P.press('x'); await P.until(() => document.querySelector('.detail')); await host('click', cx, cy, 'right'); await P.until(() => document.querySelector('.aside')); P.say('ok a right click on its page too'); await home();
  // WIN-05: a notch of the wheel, a touchpad, a finger.
  const at = () => +document.activeElement.dataset.i; let i = at();
  await host('wheel', cx, cy, 0, 120); await P.wait(200); P.same(at(), i + 1, 'a notch: the next game'); await host('wheel', cx, cy, 0, -120); await P.wait(200); P.same(at(), i, 'and back');
  for (let k = 0; k < 8; k++) await host('wheel', cx, cy, 22, 0); await P.wait(200); P.same(at(), i + 2, 'a touchpad: a game for each 80 points');
  // The grid: W3 of the contract.
  await P.press('view'); await P.until(() => document.querySelector('.grid')); await P.wait(300);
  const cells = [...document.querySelectorAll('.grid .tile')], now = P.id(), cell = cells.find(c => c.dataset.id !== now && c.getBoundingClientRect().bottom < innerHeight * .8 && c.getBoundingClientRect().top > 100);
  await move(...P.at(cell)); P.same(P.id(), now, 'the grid: hovering does not choose'); await host('click', ...P.at(cell)); await P.wait(300); P.same([P.id(), oort.layers.length], [cell.dataset.id, 1], 'one click chooses, it does not play');
  const scrolled = document.querySelector('.scroll'); await host('wheel', cx, cy, 0, 300); await P.wait(400); P.ok(scrolled.scrollTop > 0, 'the wheel scrolls the grid'); await P.press('view'); await P.wait(200);

  // WIN-03, and the keyboard's Ctrl as the Mac's ⌘.
  const g = oort.library.games.find(x => x.state === 'ready'); await P.press('lt'); for (let k = oort.library.games.indexOf(g) + 1; k > 0; k--) { oort.act('right'); await P.wait(20); } await P.wait(300);
  await P.button(9); await P.until(() => document.querySelector('.aside')); P.same(P.text('.aside h1'), g.name, '+: the options of the chosen game'); await home();
  await P.button(3); await P.until(() => document.querySelector('.find')); P.say('ok Y searches'); await home();
  await P.press('x'); await P.until(() => document.querySelector('.detail')); await P.wait(200); P.ok(/Y/.test(hint()), 'its page: ' + bar().join(' · ')); await P.button(9); await P.until(() => document.querySelector('.aside')); P.say('ok + there too'); await P.button(9); await P.until(() => !document.querySelector('.aside'), 3000, 'and + again closes them'); await P.button(3); await P.until(() => document.querySelector('.find')); P.say('ok Y there too'); await home();
  P.ok(document.querySelector('.facts') == null, 'home');
  for (const [k, s] of [['o', '.aside'], ['d', '.detail'], ['f', '.find'], ['k', '.menu'], [',', '.shell'], ['n', '.sheet']]) { await P.key(k, { ctrlKey: true }); await P.until(() => document.querySelector('.layer:not([hidden])' + s + ',.layer:not([hidden]) ' + s), 4000, 'Ctrl ' + k); await home(); } P.say('ok Ctrl O, D, F, K, comma, N');
  // A word being composed (Chinese): its keys choose in the list of the system's keyboard. Then one Enter counts, once.
  const composed = ['Enter', 'Escape', 'ArrowDown', 'ArrowUp', 'ArrowLeft'], field = () => document.activeElement, seen = [];
  const composing = async (what, still) => {
    const input = field(); P.ok(input.matches('input'), what + ': a field has the focus'); await host('compose', 'han');
    for (const k of composed) for (const flags of [{}, { isComposing: true }]) { await P.key(k, flags); P.ok(field() === input && still(), `${what}: ${k} stays with the word${flags.isComposing ? '' : ', without its flag too'}`); }
    // The key that gives the word up, then the one that ends it, as WebKit sends it: the word is over, the code is 229.
    await host('compose', ''); await P.wait(60); P.same(input.value, '', what + ': the word is given up'); await P.key('Escape', { keyCode: 229 }); P.ok(still(), what + ': and its Escape closes nothing');
    await host('compose', 'han'); await host('commit', '汉'); await P.wait(60); P.same(input.value, '汉', what + ': the word is there'); await P.key('Enter', { keyCode: 229 }); P.ok(still(), what + ': the Enter that chose it does nothing more');
  };
  await P.key('f', { ctrlKey: true }); await P.until(() => document.querySelector('.find'));
  await composing('search', () => !!document.querySelector('.find') && oort.layers.length === 2);
  const query = field(), type = text => { query.value = text; query.dispatchEvent(new Event('input', { bubbles: true })); }; type(g.name); await P.until(() => document.querySelector('.found button'));
  document.querySelector('.found').addEventListener('click', e => { seen.push('open'); e.stopPropagation(); e.preventDefault(); }, true);
  await P.key('Enter', { isComposing: true }); P.same(seen.length, 0, 'search: no result opens with a word under way'); await P.key('Enter'); P.same(seen.length, 1, 'search: then Enter opens one, once');
  await P.key('Escape'); await P.until(() => oort.layers.length === 1, 3000, 'and Escape closes the search'); P.say('ok Escape closes the search');
  await oort.dropped([P.program(RUN + '/emulator')]); await P.until(() => document.querySelector('.sheet [data-id=args]')); document.querySelector('.sheet [data-id=args]').click(); await P.until(() => document.querySelector('.typing') && field().matches('input'));
  await composing('a line of text', () => !!document.querySelector('.typing'));
  const deep = oort.layers.length; await P.key('Enter'); await P.until(() => !document.querySelector('.typing'), 3000, 'Enter saves the line'); await P.wait(200); P.same(oort.layers.length, deep - 1, 'a line of text: one Enter, one page closed'); P.ok(P.text('.layer:not([hidden]) [data-id=args]').includes('汉'), 'and the word is kept');
  // The file picker's own field; on Windows it opens on the drives, where there is nothing to search.
  if (window.SYSTEM !== 'windows') { document.querySelector('.sheet [data-id=program]').click(); await P.until(() => document.querySelector('.files [data-id=find]')); await P.press('y'); await P.until(() => field().matches('.files input')); await composing('a folder', () => !!document.querySelector('.files .field')); }
  await home();
  const zoom = () => getComputedStyle(document.documentElement).getPropertyValue('--zoom'), z = zoom(); await P.key('+', { ctrlKey: true }); await P.until(() => zoom() !== z, 3000, 'Ctrl +'); await P.key('0', { ctrlKey: true }); await P.until(() => zoom() === z, 3000, 'Ctrl 0'); P.say('ok Ctrl + and Ctrl 0');

  // The menu: five icons, Power in the middle and first, Quit last and asked.
  if (!(await ask('profiles')).list.length) { await P.press('home'); await P.until(() => document.querySelector('.menu')); await P.wait(300); await P.shot('74-menu-nobody'); P.same([...document.querySelectorAll('.orb')].map(o => o.dataset.id), ['controllers', 'library', 'power', 'activity', 'settings'], 'without a profile, Controllers in its place'); const mid = document.querySelector('.orb[data-id=power]').getBoundingClientRect(); P.ok(Math.abs(mid.left + mid.width / 2 - innerWidth / 2) < 2, 'and Power still in the middle'); if (document.querySelector('.orb[data-id=controllers]')) { await P.press('left', 2); P.same(P.id(), 'controllers', 'two to the left'); await P.button(0); await P.until(() => document.querySelector('.padmap'), 4000, 'it opens the controllers'); P.same(P.id(), 'c-controllers', 'on Controllers'); } await home(); await ask('profiles.add', { name: 'Alex' }); }
  await did(); await P.button(16); await P.until(() => document.querySelector('.menu')); await P.wait(300);
  const icons = [...document.querySelectorAll('.orb')].map(o => o.dataset.id); P.same(icons, ['profile', 'library', 'power', 'activity', 'settings'], 'the menu'); P.same(P.id(), 'power', 'opens on Power'); P.same(bar().length, 4, 'its hints: ' + bar().join(' · ')); await P.shot('74-menu');
  const orb = document.querySelector('[data-id=power]').getBoundingClientRect(); P.ok(Math.abs(orb.left + orb.width / 2 - innerWidth / 2) < 2, 'Power is in the middle of the screen');
  await P.button(0); await P.until(() => document.querySelector('.pills .key')); const power = [...document.querySelectorAll('.pills .key')].map(k => k.dataset.id); P.same(power.at(-1), 'quit', 'Quit is last of ' + power); P.ok(P.id() !== 'quit' && power.length <= 5, 'and not chosen: ' + P.id()); await P.shot('75-power');
  await P.press('down', power.length - 1); P.same(P.id(), 'quit', 'down to Quit'); await P.button(0); await P.until(() => document.querySelector('[role=alertdialog]')); P.same(P.focus(), word('Annuler', 'Cancel'), 'Quit is asked, Cancel chosen'); await P.wait(200);
  P.question(document.querySelector('[role=alertdialog]'), [word('Annuler', 'Cancel'), word('Quitter', 'Quit')], word('Annuler', 'Cancel'), word('Annuler', 'Cancel'), 'Quit'); await P.button(15); P.same(P.focus(), word('Quitter', 'Quit'), 'right reaches Quit'); await P.button(14); await P.shot('76-quit'); await P.button(0); await P.until(() => oort.layers.length === 1); P.ok(!(await did()).includes('quit'), 'nothing quit');
  // A card: up opens it, B closes the card then the menu.
  await P.button(16); await P.until(() => document.querySelector('.menu')); await P.press('left'); P.same(P.id(), 'library', 'left'); await P.press('up'); await P.until(() => document.querySelector('.pills .key')); P.same([...document.querySelectorAll('.pills .key')].map(k => k.dataset.id), ['add', 'sources', 'refresh'], 'the library’s card'); await P.shot('77-library');
  P.ok(hint().includes(word('Retour', 'Back')), 'B says Back in a card'); await P.button(1); P.same([P.id(), oort.layers.length], ['library', 2], 'B closes the card'); P.ok(hint().includes(word('Fermer', 'Close')), 'then says Close'); await P.button(4); P.same(P.id(), 'profile', 'LB: previous'); await P.button(4); P.same(P.id(), 'profile', 'and stops at the end'); await P.button(0); await P.until(() => document.querySelector('.pills .key')); await P.shot('78-profile'); await P.button(1); await P.button(1); await P.until(() => oort.layers.length === 1); P.ok(document.activeElement.matches('.shelf .tile'), 'the focus is back on its game');
  // Each door opens what it says, with the mouse.
  const door = async (id, entry, what) => { await P.press('home'); await P.until(() => document.querySelector('.menu')); await P.wait(350); await host('click', ...P.at(`.orb[data-id=${id}]`)); if (entry) { await P.until(() => document.querySelector(`.pills [data-id=${entry}]`)); await P.wait(150); await host('click', ...P.at(`.pills [data-id=${entry}]`)); } await P.until(what, 5000, `${id} ${entry}`); };
  const title = x => () => [...document.querySelectorAll('.layer:not([hidden]) h1')].some(e => e.textContent === x);
  await door('settings', null, () => document.querySelector('.shell')); await home(); await door('profile', 'edit', title(word('Compte', 'Account'))); await home(); await door('profile', 'theme', title(word('Apparence', 'Appearance'))); await home(); await door('library', 'add', title(word('Ajouter un jeu', 'Add game'))); await home(); await door('library', 'sources', title(word('Accueil', 'Home')) ).catch(() => P.until(() => document.querySelector('[data-id=addfolder]'))); P.ok(document.querySelector('[data-id=addfolder]'), 'Manage sources: the folders'); await home();
  const liveStatus = document.querySelector('#card-status');
  P.statusRegion(liveStatus, 'Before refreshing the library');
  await door('library', 'refresh', () => document.querySelector('#card.on'));
  P.cardStatus(liveStatus, word('Bibliothèque actualisée', 'Library refreshed'));
  await P.shot('79-library-refreshed');
  await home(); await door('activity', null, title(word('Centre d’activité', 'Activity center'))); await P.wait(200); await P.shot('79-activity'); await home();
  const full = power.includes('fullscreen');
  if (full) { await did(); await door('power', 'fullscreen', () => oort.layers.length === 1); await P.wait(window.HEADLESS ? 0 : 1500); if (window.HEADLESS) P.same((await did()).filter(x => x[0] === 'set_fullscreen'), [['set_fullscreen', { on: true }]], 'Full screen asks the host'); await door('power', 'fullscreen', () => oort.layers.length === 1); await P.wait(window.HEADLESS ? 300 : 1500); }
  // Outside the row closes it; a second profile brings Switch profile.
  await P.press('home'); await P.until(() => document.querySelector('.menu')); await P.wait(200); await host('click', innerWidth / 2, innerHeight * .3); await P.until(() => oort.layers.length === 1); P.say('ok a click outside closes the menu');
  if ((await ask('profiles')).list.length < 2) await ask('profiles.add', { name: 'Zoé' }); await door('profile', 'switch', () => document.querySelector('.dialog')); P.same(document.querySelectorAll('.dialog .row').length, 2, 'two profiles'); await P.shot('80-profiles'); await home();

  // WIN-02: full screen and Quit are in Settings too.
  await P.settings(); P.same(!!document.querySelector('[data-id=full][role=switch]'), full, 'Settings: Full screen, where it can be'); await did(); if (full) { document.querySelector('[data-id=full]').click(); await P.wait(window.HEADLESS ? 300 : 1500); P.same(document.querySelector('[data-id=full]').getAttribute('aria-checked'), 'true', 'it follows'); document.querySelector('[data-id=full]').click(); await P.wait(window.HEADLESS ? 200 : 1500); }
  const quit = document.querySelector('.list [data-id=quit]');
  quit.focus(); quit.click();
  P.alert(await P.until(() => document.querySelector('[role=alertdialog]')), quit, word('Annuler', 'Cancel'), 'Quit in Settings');
  await P.press('b');
  P.same(P.id(), 'quit', 'cancelling Quit restores the Settings row');
  // Refused by the host while a game runs or gets ready: the reason shows, Oort stays.
  if (window.HEADLESS) {
    try { for (const [code, why] of [['already-preparing', word('Un jeu se prépare. Attends la fin ou annule-la.', 'A game is getting ready. Wait until it is done, or cancel it.')], ['already-playing', word('Un jeu est déjà lancé.', 'A game is already running.')]]) {
      await did(); await host('busy', code); const again = document.querySelector('.list [data-id=quit]'); again.focus(); again.click();
      await P.until(() => document.querySelector('[role=alertdialog]')); await P.press('right'); await P.press('a');
      await P.until(() => liveStatus.textContent === why, 3000, `${code}: its reason`); P.ok(!(await did()).includes('quit'), `${code}: Quit is refused`);
      // Settings has drawn itself again by now.
      await P.wait(400); P.cardStatus(liveStatus, why); P.same(P.id(), 'quit', 'and the focus is back on Quit'); await P.shot('81-quit-' + code);
    } } finally { await host('busy', null); }
  }
  await P.shot('81-settings-general');
   // WIN-06: a slider says ← →, a switch says Change, the pages say Open.
   document.querySelector('[data-id=c-appearance]').click(); await P.wait(200); document.querySelector('[data-id=interfaceZoom]').focus(); await P.key('ArrowDown'); document.querySelector('[data-id=interfaceZoom]').focus(); await P.wait(80); P.ok(bar().at(-1) === '← →' + word('Modifier', 'Change'), 'a slider: ' + bar().at(-1));
  const zoomSlider = () => document.querySelector('.list [data-id=interfaceZoom]');
  const zoomValue = () => Number(zoomSlider().getAttribute('aria-valuenow'));
  P.same(zoomSlider().getAttribute('role'), 'slider', 'Settings accessibility: interface size is a slider');
  P.same(zoomSlider().getAttribute('aria-label'), word('Taille de l’interface', 'Interface size'), 'Settings accessibility: slider name has no value suffix');
  P.same(['min', 'max'].map(bound => Number(zoomSlider().getAttribute('aria-value' + bound))), [0.8, 1.25], 'Settings accessibility: slider bounds');
  const initialZoom = zoomValue();
  const percent = v => new Intl.NumberFormat(document.documentElement.lang, { style: 'percent' }).format(v);
  P.same(zoomSlider().getAttribute('aria-valuetext'), percent(initialZoom), 'Settings accessibility: current zoom as a percentage');
  const stepUp = initialZoom < 1.25;
  await P.key(stepUp ? 'ArrowRight' : 'ArrowLeft');
  await P.until(() => Math.abs(zoomValue() - initialZoom - (stepUp ? .05 : -.05)) < 1e-6, 3000, 'Settings accessibility: a keyboard step updates the exposed value');
  P.same(P.id(), 'interfaceZoom', 'the slider keeps focus');
  await P.key(stepUp ? 'ArrowLeft' : 'ArrowRight');
  await P.until(() => Math.abs(zoomValue() - initialZoom) < 1e-6, 3000, 'Settings accessibility: restore the zoom');
   document.querySelector('[data-id=c-general]').click(); await P.wait(250);
  const targetSwitch = document.querySelector('.list [role=switch]');
  targetSwitch.focus();
  const focusedAtOnce = document.activeElement === targetSwitch;
  await P.wait(60);
  const active = document.activeElement, switchHint = bar().at(-1);
  const switchState = {
    target: targetSwitch.dataset.id, focusedAtOnce, targetConnected: targetSwitch.isConnected,
    active: active?.dataset.id, role: active?.getAttribute('role'),
    onTop: oort.layers.at(-1).el.contains(active), pageFocus: document.hasFocus(), hint: switchHint,
  };
  P.ok(switchHint.includes(word('Modifier', 'Change')), 'a switch: ' + switchHint);
  if (window.SYSTEM === 'windows' && window.oortHost) P.say('[DEBUG-arm64] switch', switchState);
  // The pad in dots, and a button held.
  document.querySelector('[data-id=c-controllers]').click(); await P.until(() => document.querySelector('.padmap')); await P.wait(400); await P.button(11, 10); await P.press('b').catch(() => {}); if (!document.querySelector('.padmap')) { await P.settings(); document.querySelector('[data-id=c-controllers]').click(); await P.until(() => document.querySelector('.padmap')); }
  await P.wait(300); const marked = () => [...document.querySelectorAll('.side button')].filter(b => b === document.activeElement || b.hasAttribute('aria-current')).map(b => b.dataset.id); P.same(marked(), ['c-controllers'], 'one line of the list is marked: the page shown'); await P.shot('82-controllers');
  await P.foreground();
  PAD.buttons[7].pressed = PAD.buttons[2].pressed = true; PAD.axes[0] = .4;
  const lit = () => [...document.querySelectorAll('.layer:not([hidden]) .padmap li.on')].map(e => e.querySelector('span').firstChild.textContent).sort();
  await P.until(() => lit().length >= 2, 4000, 'held buttons drawn on the controller map');
  P.same(lit(), [word('Dernier', 'Last'), word('Détails', 'Details')].sort(), 'what is held is lit'); await P.shot('83-held');
  PAD.buttons[7].pressed = PAD.buttons[2].pressed = false; PAD.axes[0] = 0;
  await P.until(() => !lit().length, 4000, 'released buttons fade'); P.same(lit(), [], 'and goes out');
  const meets = li => { const [a, b] = [...li.children].map(c => c.getBoundingClientRect()); return a.left < b.right - 1 && b.left < a.right - 1; }; const cut = () => [...document.querySelectorAll('.layer:not([hidden]) .padmap li')].filter(e => { const r = e.getBoundingClientRect(), p = e.closest('.padmap').getBoundingClientRect(); return [...e.children].some(c => { const q = c.getBoundingClientRect(); return q.left < p.left - 1 || q.right > p.right + 1; }) || r.width < 1 || meets(e); }).map(e => e.textContent); P.same(cut(), [], 'no label leaves the map');
  const met = () => { const l = [...document.querySelectorAll('.layer:not([hidden]) .padmap li')].map(e => e.getBoundingClientRect()); return l.some((a, n) => l.some((b, m) => m > n && a.left < b.right - 1 && b.left < a.right - 1 && a.top < b.bottom - 1 && b.top < a.bottom - 1)); }; P.ok(!met(), 'no label is on another');
  document.querySelector('[data-id=controls]').click(); await P.until(() => document.querySelector('[data-id=kind]')); await P.wait(300);
  for (const kind of ['xbox', 'playstation', 'switchPro', 'joyConPair', 'joyConLeft', 'joyConRight']) { await P.wait(250); await P.shot('84-' + kind); P.same(cut(), [], kind + ': no label leaves the map'); P.ok(!met(), kind + ': no label is on another'); P.ok(document.querySelectorAll('.layer:not([hidden]) .padmap li').length >= 8, `${kind}: ${document.querySelectorAll('.layer:not([hidden]) .padmap li').length} buttons named`); const shown = P.text('[data-id=kind] .chip'); document.querySelector('[data-id=kind]').focus(); await P.press('right'); await P.wait(150); P.ok(P.text('[data-id=kind] .chip') !== shown, `${shown}, then ${P.text('[data-id=kind] .chip')}`); }
  document.querySelector('[data-id=mouse]').focus(); document.querySelector('[data-id=mouse]').scrollIntoView({ block: 'end' }); await P.wait(200); await P.shot('85-keys'); await home();

  // The list at the side: the pointer over a line shows it, the page and its mark stay; a click turns the page.
  await P.settings(); document.querySelector('[data-id=c-controllers]').click(); await P.until(() => document.querySelector('.padmap')); await P.wait(200); await move(...P.at('[data-id=c-sound]')); P.same(marked(), ['c-controllers'], 'over another line, the mark stays'); const under = document.querySelector('.side button:hover'); P.same([under?.dataset.id, !!under && getComputedStyle(under).backgroundColor !== getComputedStyle(document.querySelector('[data-id=c-general]')).backgroundColor], ['c-sound', true], 'and that line is shown ' + document.documentElement.dataset.hand + ' ' + (under && getComputedStyle(under).backgroundColor)); await P.shot('82-hover-side'); await move(cx, cy); P.same(marked(), ['c-controllers'], 'and after'); await host('click', ...P.at('[data-id=c-sound]')); await P.wait(250); P.same(marked(), ['c-sound'], 'a click: the other page'); await P.button(5); await P.wait(250); P.same(marked(), ['c-controllers'], 'RB: the next'); await home();

  // Back, pressed with the mouse: from a row to the list, then out; in a game's options too. A hint never takes the focus.
  const back = () => P.at([...document.querySelectorAll('#hints .hint')].find(x => x.textContent.includes(word('Retour', 'Back'))));
  for (const [what, enter] of [['Settings', () => P.settings()], ['a game’s options', async () => { await P.press('lt'); await P.press('right', 3); await P.key('o', { ctrlKey: true }); await P.until(() => document.querySelector('.aside')); document.querySelector('.aside [data-id=all]').click(); await P.until(() => document.querySelector('.shell')); }]]) {
    await enter(); const depth = oort.layers.length; await P.press('right'); P.ok(document.activeElement.closest('.list'), what + ': on a row'); await host('click', ...back()); await P.wait(200); P.ok(document.activeElement.closest('.side') && oort.layers.length === depth, what + ': Back goes to the list'); P.ok(!document.activeElement.closest('#hints'), 'the hint did not take the focus');
    await host('click', ...back()); await P.wait(300); P.same(oort.layers.length, depth - 1, what + ': Back again leaves'); await home();
  }
  await host('click', ...P.at([...document.querySelectorAll('#hints .hint')].find(x => x.textContent.includes(word('Centre de contrôle', 'Control center'))))); await P.until(() => document.querySelector('.menu')); await P.wait(200); await host('click', ...P.at('#hints .hint')); await P.until(() => oort.layers.length === 1, 3000, 'Close, with the mouse'); P.ok(document.activeElement.matches('.shelf .tile'), 'the focus is on its game again');

  // WIN-07 is in pad.js. WIN-08: capitals, accents; a code has digits only.
  await P.press('y'); await P.until(() => document.querySelector('.find')); P.ok(!document.querySelector('.keyboard') || true); await P.button(12, 10); await P.until(() => document.querySelector('.keyboard'));
  const press = async id => { document.querySelector(`.keyboard [data-id=${id}]`).focus(); await P.button(0); await P.wait(60); }, letter = async c => { const k = [...document.querySelectorAll('.keyboard .key')].find(x => x.textContent === c); P.ok(k, 'the key ' + c); k.focus(); await P.button(0); await P.wait(60); }, value = () => document.querySelector('.field input').value;
  await press('shift'); await P.shot('86-capitals'); await letter('Z'); await letter('o'); await press('marks'); await P.shot('87-accents'); await letter('é'); P.same(value(), 'Zoé', 'a capital, a letter, an accent'); P.ok(hint().includes(word('Tout effacer', 'Clear all')), 'WIN-13, Y is said: ' + bar().join(' · ')); await P.button(3); P.same(value(), '', 'and clears'); await P.button(1); await P.until(() => oort.layers.length === 1);
  const list = (await ask('profiles')).list, me = (await ask('profiles')).active, zoe = list.find(p => p.id !== me); await ask('profiles.select', { profile: zoe.id }); await ask('profiles.pin', { pin: '1234' }); await ask('profiles.select', { profile: me });
  await door('profile', 'switch', () => document.querySelector('.dialog')); await P.button(13, 30); document.querySelector(`.dialog [data-id="${zoe.id}"]`).focus(); await P.button(0); await P.until(() => document.querySelector('.keyboard.digits')); await P.shot('88-code'); P.same([...document.querySelectorAll('.keyboard .key')].map(k => k.textContent.trim()).filter(x => /^\d$/.test(x)).length, 10, 'a code: ten digits and no letter'); for (const c of '1234') await letter(c); await press('ok'); await P.until(() => oort.layers.length === 1, 5000, 'the code is taken'); P.same((await ask('profiles')).active, zoe.id, 'and the profile changes'); await ask('profiles.pin', { old: '1234', pin: null }).catch(() => {});
  // WIN-13: the picker closes with +.
  await P.key('n', { ctrlKey: true }); await P.until(() => document.querySelector('.sheet')); document.querySelector('.sheet [data-id=folder]').click(); await P.until(() => document.querySelectorAll('.sheet .row').length > 0 && oort.layers.length > 2); await P.wait(300);
  const picker = oort.layers.at(-1).el;
  await P.browse(RUN + '/games');
  const child = await P.until(() => [...picker.querySelectorAll('.row')].find(row =>
    row.querySelector('.what')?.firstChild?.textContent === 'CoastRunner'), 8000, 'the invented games folder');
  const folder = child.dataset.id;
  const hasFolder = () => [...picker.querySelectorAll('.row')].find(r => r.dataset.id === folder);
  child.click(); await P.until(() => !hasFolder(), 8000, 'inside the child folder');
  const parentButton = picker.querySelector('[data-id=up]');
  parentButton.focus(); parentButton.click();
  await P.until(hasFolder, 8000, 'parent shows the folder that was left');
  P.same(P.id(), folder, 'parent restores focus to the folder that was left');
  const visibleFolder = hasFolder().getBoundingClientRect(), folderList = picker.querySelector('.list').getBoundingClientRect();
  P.ok(visibleFolder.top >= folderList.top && visibleFolder.bottom <= folderList.bottom, 'the restored focus is visible');
  await P.shot('89-picker-parent');
  P.ok(bar().some(x => x.includes(word('Fermer', 'Close'))), 'the picker says how to close: ' + bar().join(' · ')); const depth = oort.layers.length; await P.button(3); P.same(oort.layers.length, depth, 'Y is not Close'); await P.button(9); P.same(oort.layers.length, depth - 1, '+ is'); await home();
  // WIN-09: hints off, a way back and the menu stay for a mouse; a controller needs neither.
  await ask('settings.set', { id: 'showButtonHints', value: false }); oort.apply((await ask('settings.save')).view); await move(cx, cy); await P.wait(100); P.same(bar().length, 1, 'hints off: ' + bar()); await P.press('x'); await P.until(() => document.querySelector('.detail')); await move(cx, cy); P.ok(bar().some(x => x.includes(word('Retour', 'Back'))), 'Back stays'); await P.shot('89-no-hints'); await host('click', ...P.at('#hints .hint')); await P.until(() => oort.layers.length === 1); P.say('ok and works'); await P.button(15); P.same(bar().length, 0, 'a controller: none'); await ask('settings.set', { id: 'showButtonHints', value: true }); oort.apply((await ask('settings.save')).view);
  // A folder dropped on the window, when the host tells of one.
  if (window.HEADLESS) { await oort.dropped([RUN + '/emulator']); await P.until(() => document.querySelector('.sheet [data-id=program]')); await P.wait(200); P.ok(P.text('.sheet [data-id=program]').includes('emulator'), 'a program dropped is ready to add'); await P.shot('90-dropped'); await home(); }

  // What the host tells: a setup step under way is in the activity center; an error offers its log.
  if (window.HEADLESS) {
    const some = oort.library.games[0]; hear('prepare', { id: some.id, progress: { value: .4, text: 'Unpacking' } }); await P.press('home'); await P.until(() => document.querySelector('.menu')); P.ok(document.querySelector('.orb[data-id=activity] .dot'), 'something is under way'); document.querySelector('.orb[data-id=activity]').click(); await P.until(() => document.querySelector('[data-id=preparing]')); P.ok(P.text('[data-id=preparing]').includes(percent(.4)), P.text('[data-id=preparing]')); hear('prepare', { id: some.id, progress: { value: .7, text: 'Unpacking' } }); await P.until(() => P.text('[data-id=preparing]').includes(percent(.7)), 4000, 'it follows'); await P.shot('94-preparing'); hear('prepare', { id: some.id, end: { done: true } }); await P.until(() => !document.querySelector('[data-id=preparing]'), 4000, 'and ends'); await home();
    await did(); hear('session', { id: some.id, name: some.name, crashed: true, seconds: 3, total: 3 }); await P.until(() => document.querySelector('[role=alertdialog]')); await P.wait(200); P.question(document.querySelector('[role=alertdialog]'), [word('Fermer', 'Close'), word('Journal', 'Log'), word('Détails', 'Details')], word('Détails', 'Details'), word('Fermer', 'Close'), 'an error, with its log'); await P.shot('95-error'); document.querySelectorAll('[role=alertdialog] .key')[1].click(); await P.wait(300); P.ok((await did()).some(x => x[0] === 'open_logs'), 'the log opens'); await home();
  }

  // A finger (last: the page keeps its size for it).
  if (window.TOUCH) {
    PAD = null; await P.press('lt'); await P.press('right', 3); await P.wait(400); i = at(); const pitch = document.querySelector('.shelf .ring').offsetWidth;
    await host('swipe', innerWidth * .6, P.at(document.activeElement)[1], innerWidth * .6 - pitch * 2.4); await P.wait(400); P.same(at(), i + 2, 'two tiles of finger: two games'); P.same(oort.layers.length, 1, 'a swipe opens nothing'); P.same(document.documentElement.dataset.hand, 'touch', 'a finger'); await P.shot('91-touch');
    P.same(getComputedStyle(document.querySelector('#hints .badge')).display, 'none', 'no button name for a finger');
    const size = s => [...document.querySelectorAll(s)].filter(e => e.getBoundingClientRect().width).map(e => Math.round(e.getBoundingClientRect().height)).sort((a, b) => a - b)[0]; P.ok(size('.tabs button') >= 44 && size('#hints button') >= 44, `WIN-11: tabs ${size('.tabs button')}, hints ${size('#hints button')}`);
    await P.key('ArrowLeft'); P.same(document.documentElement.dataset.hand, 'keys', 'the keyboard again'); await host('tap', ...P.at([...document.querySelectorAll('#hints .hint')].find(x => x.textContent.includes(word('Centre de contrôle', 'Control center'))))); await P.until(() => document.querySelector('.menu'), 3000, 'the first tap on a hint counts'); await P.wait(300); await host('tap', ...P.at('#hints .hint')); await P.until(() => oort.layers.length === 1, 3000, 'and closes it'); P.say('ok the first tap on a hint counts'); await P.wait(300);
    const next = [...document.querySelectorAll('.shelf .tile')].find(b => +b.dataset.i === at() + 1); await host('tap', ...P.at(next)); await P.wait(500); P.same([P.id(), oort.layers.length], [next.dataset.id, 1], 'a touch chooses');
    await P.settings(); await host('tap', ...P.at('[data-id=c-sound]')); await P.wait(300); P.ok(size('.side button') >= 44, 'WIN-11: the side list ' + size('.side button')); await P.shot('92-touch-settings'); await home();
    await P.press('y'); await host('tap', innerWidth / 2, innerHeight - 8); await P.until(() => document.querySelector('.keyboard'), 3000, 'the keys show for a finger'); P.ok(size('.keyboard .key') >= 44, 'WIN-11: keys ' + size('.keyboard .key')); await P.shot('93-touch-keys'); await home();
    // In the file picker, with the keys on screen: one touch on what was found opens it.
    await P.key('n', { ctrlKey: true }); await P.until(() => document.querySelector('.sheet [data-id=program]')); document.querySelector('.sheet [data-id=program]').click(); await P.until(() => document.querySelector('.sheet [data-id=add]')); document.querySelector('.layer:not([inert]) [data-id=program]').click(); await P.until(() => document.querySelector('.files .list').childElementCount); await P.browse(RUN + '/games');
    const found = () => [...document.querySelectorAll('.files .list .row')].find(r => r.querySelector('.what').firstChild.textContent === 'CoastRunner'), inside = () => P.text('.files .where .sub'); await P.until(found); await P.until(() => !document.querySelector('#card.on'), 9000, 'the last notice leaves'); const folder = inside(); await host('tap', ...P.at('.files [data-id=find]')); await P.until(() => document.querySelector('.files .keyboard')); await P.wait(300); await host('tap', ...P.at(found())); await P.until(() => inside() !== folder, 3000, 'one touch on a folder found opens it'); P.ok(!document.querySelector('.files .keyboard'), 'and the keys leave'); document.querySelector('.files [data-id=cancel]').click(); await home();
  }
  P.ok(document.documentElement.scrollWidth <= innerWidth, 'nothing leaves the window');
});
