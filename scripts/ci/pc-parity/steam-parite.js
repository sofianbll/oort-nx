/* Tranche 1 · parité PC : les rangées Steam (et voisines) partout où la page les dessine, avant et après.
   Même DOM (identité, rôle, état coché, textes, aide) et mêmes images, sur la base et sur la branche.
   Lancé par headless.mjs (Chromium sans fenêtre, son coupé, vrai oort-core, Steam inventé). Rien n'est joué ni envoyé. */
window.GUIDE = true;
probe(async P => {
  const ask = oort.ask, shots = [];
  const clean = s => (s || '').replace(/[-]/g, '').replace(/\s+/g, ' ').trim();
  const rows = sel => [...document.querySelectorAll(sel)].map(r => ({
    id: r.dataset.id ?? null, role: r.getAttribute('role'), checked: r.getAttribute('aria-checked'),
    disabled: r.getAttribute('aria-disabled'), what: clean(r.querySelector('.what')?.textContent),
    value: clean(r.querySelector('.value')?.textContent), sub: clean(r.querySelector('.sub')?.textContent),
    help: r.dataset.help ?? null, text: clean(r.textContent) }));
  // The moving cloud behind the first steps differs from one run to the next: hidden for the picture, put back after.
  const still = async name => { const cloud = document.getElementById('cloud'); cloud.style.visibility = 'hidden'; await P.shot(name); cloud.style.visibility = ''; shots.push(name); };
  const snap = async (name, sel) => { P.say('SNAPSHOT', name, JSON.stringify(rows(sel))); await still(name); };
  const top = () => oort.layers.at(-1);
  const steamHere = (await ask('steam')).found;

  // 1. Les premiers pas, page « games » : Steam proposé, basculé, enregistré en avançant.
  await P.until(() => document.querySelector('.steps'), 8000, 'the first steps');
  for (const want of ['2 / 5', '3 / 5']) { document.querySelector('.steps [data-id=continue]').click(); await P.until(() => P.text('.steps .count') === want, 8000, want); }
  await P.until(() => document.querySelector('.steps [data-id=steam]') && !/Looking|Recherche/.test(P.text('.steps [data-id=steam]')), 8000, 'Steam read');
  await P.wait(300);
  await snap('guide-games', '.steps .row');
  const steamRow = () => document.querySelector('.steps [data-id=steam]');
  steamRow().focus(); await P.press('a'); await P.wait(300);
  await snap('guide-games-flip', '.steps .row');
  steamRow().focus(); await P.press('a'); await P.wait(300);
  await snap('guide-games-flip-back', '.steps .row');
  P.say('FACT', 'before-continue', JSON.stringify(await ask('steam')));
  document.querySelector('.steps [data-id=continue]').click();
  await P.until(() => P.text('.steps .count') === '4 / 5', 8000, 'online page');
  await P.wait(500);
  P.say('FACT', 'after-continue', JSON.stringify({ steam: await ask('steam'), total: (await ask('library')).total }));
  await P.press('b'); await P.until(() => P.text('.steps .count') === '3 / 5', 8000, 'back to games');
  await P.until(() => document.querySelector('.steps [data-id=steam]') && !/Looking|Recherche/.test(P.text('.steps [data-id=steam]')), 8000, 'Steam read again');
  await P.wait(300);
  await snap('guide-games-again', '.steps .row');
  // Off this time, then on: the guide writes the shown choice only if it differs.
  steamRow().focus(); await P.press('a'); await P.wait(300);
  document.querySelector('.steps [data-id=continue]').click();
  await P.until(() => P.text('.steps .count') === '4 / 5', 8000, 'online page again');
  await P.wait(500);
  P.say('FACT', 'after-continue-off', JSON.stringify({ steam: await ask('steam'), total: (await ask('library')).total }));
  document.querySelector('.steps [data-id=continue]').click();   // « No »
  await P.until(() => P.text('.steps .count') === '5 / 5', 8000, 'done page');
  document.querySelector('.steps [data-id=continue]').click();
  await P.until(() => oort.layers.length === 1, 8000, 'the library');
  await P.wait(600);

  // 2. Ajouter un jeu : Steam proposé quand il est là et éteint, puis plus.
  await P.key('n', { ctrlKey: true }); await P.until(() => document.querySelector('.sheet'), 5000, 'Add game');
  await P.wait(300);
  await snap('add-off', '.sheet .row');
  if (steamHere) {
    document.querySelector('.sheet [data-id=steam]').focus(); await P.press('a');
    await P.until(() => oort.layers.length === 1 && oort.library.games.length > 0, 8000, 'Steam added, sheets closed');
    await P.wait(600);
    P.say('FACT', 'after-add', JSON.stringify({ steam: await ask('steam'), total: (await ask('library')).total, focus: P.id() }));
    await P.key('n', { ctrlKey: true }); await P.until(() => document.querySelector('.sheet'), 5000, 'Add game again');
    await P.wait(300);
    await snap('add-on', '.sheet .row');
  }
  while (oort.layers.length > 1) await P.press('b');
  await P.wait(300);

  // 3. Centre d'activité : Steam qui télécharge encore.
  await P.key('k', { ctrlKey: true }); await P.until(() => document.querySelector('.menu [data-id=activity]'), 5000, 'the menu');
  document.querySelector('.menu [data-id=activity]').click();
  await P.until(() => top().activity, 5000, 'Activity center'); await P.wait(400);
  await snap('activity', '.sheet .row');
  if (steamHere) {
    document.querySelector('.sheet [data-id=steam]')?.click();
    await P.until(() => document.querySelector('.shell'), 5000, 'Settings from the activity');
    await P.wait(400);
    P.say('FACT', 'activity-opens', JSON.stringify({ focus: P.id(), page: document.querySelector('.side [aria-current=page]')?.dataset.id }));
  }
  while (oort.layers.length > 1) await P.press('b');
  await P.wait(300);

  // 4. Réglages › Intégrations : Steam, Infos en ligne, Effacer, Programmes.
  await P.settings(); [...document.querySelectorAll('.side button')].find(b => b.dataset.id === 'c-integrations').click();
  await P.until(() => document.querySelector('.shell .list [data-id=steam]'), 5000, 'Integrations'); await P.wait(300);
  await snap('settings', '.shell .list .row');
  const row = id => document.querySelector(`.shell .list [data-id="${id}"]`);
  row('steam').focus(); await P.press('a');
  await P.until(() => row('steam')?.getAttribute('aria-checked') === (steamHere ? 'false' : 'true'), 5000, 'Steam switched'); await P.wait(400);
  await snap('settings-steam-switched', '.shell .list .row');
  P.say('FACT', 'settings-switched', JSON.stringify({ steam: await ask('steam'), total: oort.library.games.length, focus: P.id() }));
  row('online').focus(); await P.press('a');
  await P.until(() => row('online')?.getAttribute('aria-checked') === 'true', 5000, 'online on'); await P.wait(400);
  await snap('settings-online-on', '.shell .list .row');
  if (row('clear')) {
    row('clear').focus(); await P.press('a');
    await P.until(() => document.querySelector('[role=alertdialog]'), 3000, 'Delete asks first'); await P.wait(300);
    P.say('SNAPSHOT', 'settings-clear-question', JSON.stringify({ title: P.text('[role=alertdialog] h1'), text: P.text('[role=alertdialog] p'), keys: [...document.querySelectorAll('[role=alertdialog] button')].map(b => clean(b.textContent)), focus: clean(document.activeElement?.textContent) }));
    await still('settings-clear-question');
    await P.press('a'); await P.wait(400);
    P.say('FACT', 'clear-cancelled', JSON.stringify({ online: await ask('online'), focus: P.id() }));
  }
  row('prog').focus(); await P.press('a');
  await P.until(() => document.querySelector('.sheet'), 3000, 'Programs opens a sheet'); await P.wait(300);
  P.say('FACT', 'programs-opens', JSON.stringify({ sheet: clean(document.querySelector('.sheet h1')?.textContent), rows: [...document.querySelectorAll('.sheet .row')].map(r => r.dataset.id) }));
  await P.press('b'); await P.wait(300);
  // Retour, B et Échap : la même barre latérale, rien demandé au cœur.
  row('steam').focus(); await P.key('Escape'); await P.wait(200);
  P.say('FACT', 'escape', JSON.stringify({ focus: P.id() }));
  while (oort.layers.length > 1) await P.press('b');
  P.say('SHOTS', JSON.stringify(shots));
});
