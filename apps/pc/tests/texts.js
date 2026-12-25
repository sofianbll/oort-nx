/* Every screen in the seven languages, then in an invented one 40 % longer than English: no text is cut, in width or in
   height, with the names of the keys and those of a controller in the bar. Twelve pictures a language, in a large window.
   What only the stand-in host can say (a game that starts, stops, gets ready; Oort that cannot start) is left out in an
   installed app. */
probe(async P => {
  const { STRINGS } = await import(new URL('gen/strings.js', location.href).href), ask = oort.ask, began = performance.now();
  const $ = s => document.querySelector(s), front = s => { const e = oort.layers.at(-1).el; return e.matches(s) ? e : e.querySelector(s); }, settle = () => P.wait(60), pictures = window.PICTURES ?? innerWidth > 1000;
  const longer = text => text.split(/(%(?:\d+\$)?(?:lld|@|d))/).map((part, i) => {
    let due = .5;
    return i % 2 ? part : [...part].map(c => { due += .4; if (due < 1 || !/\p{L}/u.test(c)) return c; due -= 1; return c + c.toLowerCase(); }).join('');
  }).join('');
  const invented = Object.fromEntries(Object.entries(STRINGS.en).map(([k, v]) => [k, typeof v === 'string' ? longer(v) : Object.fromEntries(Object.entries(v).map(([n, s]) => [n, longer(s)]))]));
  const length = texts => Object.values(texts).reduce((n, v) => n + (typeof v === 'string' ? v : v.other).length, 0);
  P.ok(length(invented) / length(STRINGS.en) > 1.38, 'the invented language is longer: ' + (length(invented) / length(STRINGS.en)).toFixed(2));

  const all = new Map(); let tag = '', screens = 0;
  const look = async (name, picture) => {
    await settle(); screens++;
    const seen = new Set();
    for (const hand of ['pad', 'keys']) { oort.hand[hand](); for (const x of P.cut()) seen.add(x); }
    for (const x of seen) all.set(`${name} ${x}`, [...all.get(`${name} ${x}`) || [], tag]);
    if (seen.size) P.ok(false, `${tag} ${name}: ${[...seen].join(' | ')}`);
    if (picture && pictures && tag !== 'invented') { oort.hand.pad(); await settle(); await (window.oortHost ? P.host('shot', `${tag}-${picture}-${name}`) : P.shot(`${tag}-${picture}-${name}`)); oort.hand.keys(); }
  };
  // A list that scrolls sideways shows the one chosen.
  const inSight = (list, chosen, name) => { const box = list.getBoundingClientRect(), one = chosen.getBoundingClientRect(); if (one.left < box.left - 1 || one.right > box.right + 1) { all.set(`${name} sight`, [tag]); P.ok(false, `${tag} ${name}: the one chosen is out of sight`); } };
  const xbox = { name: 'Xbox Wireless Controller', b: {}, ax: [0, 0, 0, 0] };
  const back = async (left = 1) => { for (let i = 0; oort.layers.length > left && i < 12; i++) { oort.act(front('[data-id=up]') ? 'menu' : 'b'); await P.wait(20); } if (oort.layers.length > left) throw new Error('could not go back'); await settle(); };
  const press = async (id, there) => { const e = front(`[data-id="${CSS.escape(id)}"]`); if (!e) throw new Error('no ' + id); e.focus({ preventScroll: true }); e.click(); await P.until(there, 5000, 'after ' + id); await settle(); };
  const on = name => { const g = oort.library.games.find(x => x.name === name), home = oort.layers[0]; oort.act('lt'); for (let i = oort.library.games.indexOf(g) + 1; i--;) oort.act('right'); if (P.id() !== g.id) throw new Error('not on ' + name); return home; };
  const deep = () => oort.layers.length;

  const library = async () => {
    oort.act('lt'); await look('home-add');
    on('Lunar Observatory'); await look('home', '01'); on('Damaged'); await look('home-damaged');
    oort.pad(null); await P.until(() => $('.padname').textContent.includes(STRINGS[document.documentElement.lang]['No controllers connected']), 3000, 'no controller'); await look('home-no-controller'); oort.pad(xbox); await P.until(() => $('.padname').textContent.includes('Xbox'), 3000, 'the controller');
    // The tabs, then again in too little room for them.
    for (let i = 0; i < 6; i++) {
      await look('tab-' + i);
      const bar = $('.tabs'); inSight(bar, $('.tabs [aria-selected=true]'), 'tab-' + i);
      bar.style.maxWidth = '240px'; dispatchEvent(new Event('resize')); await settle(); inSight(bar, $('.tabs [aria-selected=true]'), 'narrow tab-' + i); bar.style.maxWidth = '';
      if ($('.tabs [role=tab]:last-of-type').getAttribute('aria-selected') === 'true') break;
      const was = $('.tabs [aria-selected=true]').textContent; oort.act('rb'); await P.until(() => $('.tabs [aria-selected=true]').textContent !== was); await P.wait(220);
    }
    $('.tabs [role=tab]').click(); await P.until(() => oort.library.games.length > 20 && $('.shelf')); await settle();
    // An empty library, then one whose drive is away.
    const kept = { ...oort.library };
    Object.assign(oort.library, { games: [], total: 0, missing: [] }); oort.layers[0].redraw(); await look('empty');
    oort.library.missing = ['/media/games']; oort.layers[0].redraw(); await look('drive-away');
    Object.assign(oort.library, kept, { missing: ['/media/games'] }); oort.layers[0].redraw(); oort.act('lt'); await look('drive-away-shelf');
    oort.library.missing = kept.missing; oort.layers[0].redraw();
    on('Coast Runner'); oort.act('view'); await P.until(() => $('.grid')); await look('grid', '02'); oort.act('view'); await P.until(() => $('.shelf'));
    oort.act('rs'); await P.until(() => front('[data-id=playtime]')); await look('sort');
    // What a filter leaves out is said beside the tabs, and in place of the games.
    front('[data-id="Already played"]').click(); await P.until(() => $('.sift span')); await look('sort-chosen'); await back(); await look('home-filtered'); inSight($('.tabs'), $('.tabs [aria-selected=true]'), 'home-filtered');
    oort.act('rs'); await P.until(() => front('[data-id="All games"]')); front('[data-id="All games"]').click(); await P.until(() => !$('.sift span') && oort.library.games.length > 20); await back();
    oort.act('y'); await P.until(() => $('.find input')); const q = $('.find input'); q.value = 'zzz'; q.dispatchEvent(new Event('input')); await P.until(() => $('.found .say')); await look('search', '03'); await back();
  };
  const game = async () => {
    on('Lunar Observatory'); oort.act('x'); await P.until(() => front('.detail')); await look('game', '04');
    await press('primary', () => P.id() === 'input-game'); await look('game-files'); await press('input-game', () => deep() === 3); await look('picker-game'); await back();
    on('Tidal Works'); oort.act('x'); await P.until(() => front('[data-id=option-hd]')); await look('game-setup'); await back();
    on('Lunar Observatory'); oort.act('menu'); await P.until(() => front('.aside')); await look('panel'); await press('all', () => front('.side')); await look('options', '05');
    for (const b of [...front('.side').querySelectorAll('button')].slice(1).map(b => b.dataset.id)) { await press(b, () => front(`.side [data-id=${b}]`).hasAttribute('aria-current')); await look('options-' + b); }
    await back();
  };
  // Each row's own help is read too: it takes the lines it needs.
  const settings = async () => {
    await P.settings();
    const page = async (name, picture) => { await look(name, picture); for (const row of front('.list').querySelectorAll('.row')) { row.focus({ preventScroll: true }); await look(`${name}-${row.dataset.id}`); } };
    for (const id of [...front('.side').querySelectorAll('button')].map(b => b.dataset.id)) {
      await press(id, () => front(`.side [data-id=${id}]`).hasAttribute('aria-current')); inSight(front('.side'), front('.side [aria-current]'), 'settings-' + id); await page('settings-' + id, { 'c-general': '06', 'c-controllers': '07' }[id]);
      for (const sub of [...front('.list').querySelectorAll('[data-id^=sub-]')].map(r => r.dataset.id)) { await press(sub, () => !front(`[data-id=${sub}]`)); await page('settings-' + sub); oort.act('b'); await P.until(() => front(`[data-id=${sub}]`)); }
    }
    await press('c-home', () => front('[data-id=addfolder]')); front('.list .row[data-id^=f]').click(); await P.until(() => front('[role=alertdialog]')); await look('remove-folder'); oort.act('b'); await settle();
    await press('c-controllers', () => front('[data-id=controls]')); await press('controls', () => front('.boxes')); await look('controls'); front('.boxes .box:last-child').scrollIntoView(); await look('controls-end'); await back(2);
    await press('c-general', () => front('[data-id=appLanguage]')); await press('quit', () => front('[role=alertdialog]')); await look('quit'); oort.act('b'); await settle();
    await press('appLanguage', () => front('[role=radio]')); await look('languages'); oort.act('b'); await P.until(() => front('[data-id=startInFullscreen]'));
    await press('startInFullscreen', () => front('.draft')); await press('restoreLastGame', () => front('.draft')); P.same((await ask('settings')).changes.length, 2, `${tag} draft: two changes wait`); await look('draft', '08');
    oort.act('b'); oort.act('b'); await P.until(() => front('[role=alertdialog]')); await look('save', '09'); front('.keys .danger').click(); await P.until(() => deep() === 1); await settle();
  };
  const adding = async () => {
    await P.key('n', { ctrlKey: true }); await P.until(() => front('.sheet [data-id=program]')); await look('add', '10');
    await press('program', () => front('[data-id=browse]')); await look('programs');
    // The file picker: its two columns, then its search. On Windows it opens on the drives, where there is nothing to search.
    await press('browse', () => front('.files .places .row')); await look('picker'); if (front('.files [data-id=find]')) { await press('find', () => front('.files .field')); await look('picker-search'); oort.act('b'); await P.until(() => !front('.files .field')); }
    await back(2);
    await press('folder', () => front('.files .places .row')); await look('picker-folder', '11'); await back();
    // A program chosen: its page, and a line of text.
    await oort.dropped([P.program(RUN + '/emulator')]); await P.until(() => front('.sheet [data-id=args]')); await look('program'); await press('args', () => front('.typing')); await look('typing'); await back();
  };
  const menu = async () => {
    await P.key('k', { ctrlKey: true }); await P.until(() => $('.menu'));
    for (const b of [...document.querySelectorAll('.menu .orb')]) { b.focus(); await look('menu-' + b.dataset.id); if (b.getAttribute('aria-haspopup')) { b.click(); await look('menu-' + b.dataset.id + '-open', b.dataset.id === 'library' && '12'); oort.act('b'); } }
    oort.act('b'); await P.until(() => deep() === 1);
    const item = async (orb, id) => { await P.key('k', { ctrlKey: true }); await P.until(() => $('.menu')); $(`.menu [data-id=${orb}]`).click(); await settle(); if (id) $(`.menu [data-id=${id}]`).click(); await P.until(() => !$('.menu')); await P.wait(120); };
    await item('activity'); await P.until(() => front('.sheet')); await look('activity'); await back();
    await item('library', 'refresh'); await P.until(() => $('#card.on')); await look('card'); $('#card').classList.remove('on');
  };
  const integrations = async () => {
    const list = await P.integrations(); await look('integrations');
    for (const id of [...list.querySelectorAll('.screen-row')].map(r => r.dataset.id)) {
      await press(id, () => front('.screen-view').dataset.screen.endsWith('.' + id)); await look('integrations-' + id); oort.act('b'); await P.until(() => front('.screen-view').dataset.screen === 'integrations');
    }
    await back();
  };
  const guide = async () => {
    oort.guide(); await P.until(() => $('.steps'));
    for (let i = 1; i <= 5; i++) { await P.until(() => P.text('.steps .count') === `${i} / 5`, 8000, 'step ' + i); if (i === 3) await P.until(() => front('.steps [data-id=steam]')); await look('guide-' + i); front('.steps [data-id=continue]').click(); }
    await P.until(() => deep() === 1); await settle();
  };
  const playing = async () => {
    if (!window.hear) return;
    const g = oort.library.games.find(x => x.name === 'Coast Runner'), id = g.id;
    on(g.name); oort.act('a'); await P.until(() => $('.launch')); await look('launch'); await P.until(() => $('.launch [data-id=close]'), 6000); await look('launch-late');
    $('.launch [data-id=close]').click(); await P.until(() => front('[role=alertdialog]')); await look('close-game'); oort.act('b');
    // The library while it runs, and what Oort NX refuses meanwhile.
    oort.act('b'); await P.until(() => deep() === 1 && P.id() === 'primary'); await look('home-running'); on('Harbour'); oort.act('a'); await P.until(() => $('#card.on')); await look('close-first'); $('#card').classList.remove('on');
    hear('session', { id, name: g.name, crashed: true, seconds: 5, total: 60 }); await P.until(() => front('[role=alertdialog]')); await look('stopped'); oort.act('b'); await settle();
    hear('session', { id, name: g.name, crashed: true, error: 'disk', uncounted: 'disk' }); await P.until(() => front('[role=alertdialog]')); await look('stopped-uncounted'); oort.act('b'); await settle();
    hear('session', { id, name: g.name, error: 'disk' }); await P.until(() => front('[role=alertdialog]')); await look('time-not-saved'); oort.act('b'); await settle();
    hear('session', { id, name: g.name, seconds: 4000, total: 90000 }); await P.until(() => $('#card.on')); await look('session-card'); $('#card').classList.remove('on');
    hear('prepare', { id, end: { missing: ['built.pak'] } }); await P.until(() => front('[role=alertdialog]')); await look('not-ready'); await back();
  };

  if (!(await ask('folders')).folders.length) await ask('folders.add', { path: RUN + '/games' });
  await ask('settings.set', { id: 'reduceMotion', value: true }); await ask('settings.set', { id: 'interfaceSounds', value: false }); oort.apply((await ask('settings.save')).view);
  dispatchEvent(new Event('focus')); await P.until(() => oort.library.games.length > 20);
  await P.foreground(); oort.pad(xbox); await P.wait(500);
  // The measure first: a button held on one line is seen, whether its text still fits or not.
  on('Lunar Observatory'); await settle();
  for (const [rule, what] of [['', ''], ['.key{white-space:nowrap}', 'cannot wrap'], ['.key{white-space:nowrap;max-width:3em}', 'out of its button']]) {
    const style = document.createElement('style'); style.textContent = rule; document.head.append(style); await settle();
    const seen = P.cut(); style.remove();
    P.ok(what ? seen.some(x => x.startsWith(what)) : !seen.length, `the measure sees ${what || 'nothing wrong'} with « ${rule} »: ${seen.join(' | ')}`);
  }
  const speak = async language => { await ask('settings.set', { id: 'appLanguage', value: language }); oort.apply((await ask('settings.save')).view); await P.until(() => document.documentElement.lang === language); };
  // Between the small window and the large one, the bar above the library is the tightest: the library alone.
  const english = STRINGS.en, between = innerWidth > 760 && innerWidth <= 1000;
  for (const language of window.LANGUAGES || [...Object.keys(STRINGS), 'invented']) {
    const t0 = performance.now(), before = all.size; tag = language; screens = 0;
    if (language === 'invented') { await speak('fr'); STRINGS.en = invented; }
    await speak(language === 'invented' ? 'en' : language);
    for (const part of between ? [library] : [library, game, settings, adding, menu, integrations, guide, playing]) await part();
    P.ok(all.size === before, `${language}: ${screens} screens in ${((performance.now() - t0) / 1000).toFixed(0)} s, ${all.size - before} kinds of cut`);
  }
  // Oort could not start: the page is loaded once more beside the first, over a core that refuses. Tauri's own functions
  // cannot be replaced, so an installed app leaves this out. The last screens, as nothing works after them.
  if (window.hear) {
    const core = window.__TAURI__.core, invoke = core.invoke; let why = '', wanted = 'en';
    core.invoke = (name, args) => name === 'core' ? Promise.reject(why) : invoke(name, args);
    Object.defineProperty(navigator, 'languages', { get: () => [wanted], configurable: true });
    for (const language of [...Object.keys(STRINGS), 'invented']) for (why of ['core-start', 'already-open']) {
      tag = language; wanted = language === 'invented' ? 'en' : language; STRINGS.en = language === 'invented' ? invented : english;
      delete document.documentElement.dataset.ready;
      await import(new URL(`app.js?${language}-${why}`, location.href).href);
      await P.until(() => document.documentElement.dataset.ready === 'error', 5000, 'the page of the error');
      P.same(P.text('.empty h1'), (language === 'invented' ? invented : STRINGS[language])[why === 'core-start' ? 'Oort NX could not start' : 'Oort NX is already open'], `${tag} ${why}`);
      await settle(); const seen = P.cut(); P.ok(!seen.length, `${tag} error-${why}: nothing cut ${seen.join(' | ')}`);
    }
    core.invoke = invoke;
  }
  P.say('every language in', ((performance.now() - began) / 1000).toFixed(0), 's');
});
