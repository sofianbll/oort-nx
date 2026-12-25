/* The language changes from Settings, with a page waiting under it: every open page is drawn again, the row in focus and
   the changes not saved stay. Then the language is saved, and Automatic takes the computer's again. */
probe(async P => {
  const { STRINGS } = await import(new URL('gen/strings.js', location.href).href), ask = oort.ask, lang = () => document.documentElement.lang;
  const say = (key, language = lang()) => STRINGS[language][key], heading = () => P.text('.layer:not([hidden]) .col h1'), own = lang();
  const row = id => document.querySelector(`.shell [data-id="${id}"]`), value = async () => (await ask('settings')).categories.flatMap(c => c.rows).find(r => r.id === 'appLanguage');
  // Pages under Settings, the file picker with its search open among them, and a change that is not saved. On Windows the picker opens on the drives, where there is nothing to search.
  await P.key('n', { ctrlKey: true }); (await P.until(() => document.querySelector('.sheet [data-id=program]'))).click(); (await P.until(() => document.querySelector('.sheet [data-id=browse]'))).click(); await P.until(() => document.querySelector('.files .places .row'));
  const searched = document.querySelector('.files [data-id=find]'); if (searched) { searched.click(); await P.until(() => document.querySelector('.files .field input')); }
  await P.settings(); await P.shot('20-settings'); const kept = (await ask('settings')).categories.flatMap(c => c.rows).find(r => r.id === 'startInFullscreen').value;
  row('startInFullscreen').focus(); await P.press('a'); await P.until(() => document.querySelector('.draft'));
  // The list: each language under its own name, the one in use has the focus.
  row('appLanguage').focus(); await P.press('a'); await P.until(() => P.id() === 'language-auto', 4000, 'the list opens on the language in use');
  P.same(heading(), say('App language'), 'the list has its title');
  P.same([...document.querySelectorAll('[role=radio] .what')].slice(1).map(e => e.textContent), ['English', 'Français', 'Deutsch', 'Español', 'Italiano', 'Português (Brasil)', '简体中文'], 'each language under its own name');
  P.ok(row('language-auto').textContent.includes(new Intl.DisplayNames([own], { type: 'language' }).of(own.split('-')[0])), 'Automatic names the language it takes: ' + row('language-auto').textContent); await P.shot('21-languages');
  for (const { value: language } of (await value()).options.slice(1)) {
    await P.press('down'); P.same(P.id(), 'language-' + language, 'down, to the next one'); await P.press('a');
    await P.until(() => lang() === language && row('language-' + language)?.getAttribute('aria-checked') === 'true', 5000, language + ' is tried at once');
    await P.until(() => P.id() === 'language-' + language, 3000, language + ': the focus stays');
    P.same(document.querySelectorAll('[role=radio][aria-checked=true]').length, 1, language + ': one choice');
    P.same(heading(), say('App language'), language + ': the page is drawn again');
    P.same([...document.querySelectorAll('.layer[hidden] .sheet h1')].map(e => e.textContent), [say('Add game'), say('Add a program'), say('Choose the program')], language + ': so are the pages under it');
    if (searched) { const field = document.querySelector('.layer[hidden] .files .field input'); P.same([field?.placeholder, field?.ariaLabel], [say('Search this folder'), say('Search this folder')], language + ': and the search of the file picker'); }
    P.ok(document.querySelector('.layer[hidden] .tabs')?.textContent.includes(say('All games')), language + ': and the library');
    P.same((await ask('settings')).changes.map(c => c.id).sort(), ['appLanguage', 'startInFullscreen'], language + ': nothing is saved, nothing is lost');
    await P.shot('22-list-' + language);
    await P.press('b'); P.same(P.id(), 'appLanguage', 'B comes back to its row'); await P.shot('23-settings-' + language);
    // Under the row: a note and the report, as long as no person has read the language (TranslationReview.json, by the core).
    const report = (await ask('view')).reportTranslation, note = row('appLanguage').querySelector('small')?.textContent;
    P.same([note, row('reportTranslation')?.querySelector('.what').textContent], report ? [say('Translated by AI, review in progress'), say('Report a translation error')] : [undefined, undefined], language + (report ? ': says it was translated by AI' : ': says nothing, a person has read it'));
    if (report) {
      P.ok(report.endsWith('-%20' + language), language + ': the report names it'); await P.press('down'); P.same(P.id(), 'reportTranslation', 'down, to the report');
      if (window.HEADLESS) { await P.host('did'); await P.press('a'); P.same(await P.host('did'), [['open_link', { url: report }]], language + ': A asks the host for that page, and nothing else'); }
      await P.press('up');
    }
    await P.press('a'); await P.until(() => P.id() === 'language-' + language, 4000, 'and in again');
  }
  // Leaving without saving puts everything back; the page under Settings is where it was.
  await P.press('b'); await P.press('b'); await P.press('b'); (await P.until(() => document.querySelector('[role=alertdialog] .danger'))).click();
  await P.until(() => !document.querySelector('.shell') && lang() === own, 5000, 'the language comes back'); P.same(P.text('.layer:not([hidden]) .sheet h1'), say('Choose the program'), 'the page under it too');
  P.same((await ask('settings')).pending, false, 'nothing is left to save');
  // Saved, it is there at the next start.
  await P.settings(); row('appLanguage').focus(); await P.press('a'); await P.until(() => P.id() === 'language-auto'); row('language-pt-BR').click(); await P.until(() => lang() === 'pt-BR' && document.querySelector('.draft [data-id=save]')); document.querySelector('.draft [data-id=save]').click(); await P.until(() => !document.querySelector('.draft'));
  P.same([(await ask('hello')).view.language, (await value()).pending], ['pt-BR', false], 'saved');
  await ask('settings.set', { id: 'appLanguage', value: 'auto' }); oort.apply((await ask('settings.save')).view); await P.until(() => lang() === own); P.same((await ask('settings')).categories.flatMap(c => c.rows).find(r => r.id === 'startInFullscreen').value, kept, 'the other setting was not kept');
  // The keys that change the size of the interface save that size, not what waits in Settings.
  await P.press('b'); row('startInFullscreen').focus(); await P.press('a'); await P.until(() => document.querySelector('.draft'));
  const size = () => getComputedStyle(document.documentElement).getPropertyValue('--zoom'), usual = size();
  for (const [k, there] of [['+', () => size() !== usual], ['0', () => size() === usual]]) {
    await P.key(k, { ctrlKey: true }); await P.until(there, 3000, 'Ctrl ' + k); await P.wait(250);
    P.same((await ask('settings')).changes.map(c => c.id), ['startInFullscreen'], `Ctrl ${k}: the other change still waits`);
  }
  // The guide opened from Settings saves the language it changes, not what waits in Settings.
  row('guide').click(); await P.until(() => document.querySelector('.steps [data-id=appLanguage]'));
  document.querySelector('.steps [data-id=appLanguage]').focus(); await P.press('right'); await P.until(() => lang() === 'en', 4000, 'the guide changes the language'); await P.wait(250);
  P.same((await ask('settings')).changes.map(c => c.id), ['startInFullscreen'], 'the other change still waits');
  await ask('settings.discard'); await ask('settings.set', { id: 'appLanguage', value: 'auto' }); oort.apply((await ask('settings.save')).view); document.querySelector('.steps [data-id=skip]').click(); await P.until(() => !document.querySelector('.steps') && lang() === own, 5000, 'the guide closes');
  for (let i = 0; oort.layers.length > 1 && i < 9; i++) await P.press(document.querySelector('.layer:not([hidden]) .files') ? 'menu' : 'b');
  P.same(oort.layers.length, 1, 'back in the library');
  P.ok(document.documentElement.scrollWidth <= innerWidth, 'nothing leaves the window');
});
