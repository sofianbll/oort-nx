/* The Chinese texts are drawn, by the font a player should get: font=own on a computer without a Chinese font (Oort's own),
   font=system where there is one (never Oort's, which is not even read). The browser says which font drew each text: a box
   for a missing character would count for another font. Needs headless.mjs. */
probe(async P => {
  // Not the private characters between the two: the icons are there.
  const HAN = /[\u2e80-\ud7ff\uf900-\uffef]/g, face = () => [...document.fonts].find(f => f.family.includes('Oort Chinese')), own = FONT === 'own';
  let texts = 0, characters = 0; const names = new Set();
  const look = async screen => {
    await document.fonts.ready; await P.wait(300);
    const games = new Set(oort.library.games.map(g => g.name)), shown = [];
    for (const e of document.querySelectorAll('.layer:not([hidden]) *,#hints *')) {
      const text = [...e.childNodes].filter(n => n.nodeType === 3).map(n => n.data).join('');
      // The browser counts the glyphs of an element with those of what it holds.
      if (text.match(HAN) && !games.has(text) && e.checkVisibility()) shown.push([e, e.textContent]);
    }
    shown.forEach(([e], i) => e.setAttribute('data-han', i));
    const fonts = await P.host('fonts', 'data-han'), wrong = [];
    shown.forEach(([e, text], i) => {
      const count = text.match(HAN).length, right = fonts[i].filter(f => f.isCustomFont === own && (own ? f.familyName.startsWith('Noto Sans SC') : true));
      if (right.reduce((sum, f) => sum + f.glyphCount, 0) < count) wrong.push(`${text.slice(0, 20)}: ${fonts[i].map(f => `${f.familyName} ${f.glyphCount}`)}`);
      right.forEach(f => names.add(f.familyName)); texts++; characters += count; e.removeAttribute('data-han');
    });
    P.ok(!wrong.length && fonts.length === shown.length, `${screen}: ${shown.length} texts${wrong.length ? ', not by the right font: ' + wrong.slice(0, 4).join(' | ') : ''}`);
  };
  // Another language: the one text in Chinese is the name of that language in the list.
  await P.settings(); const list = async () => { document.querySelector('.shell [data-id=appLanguage]').click(); await P.until(() => document.querySelector('[data-id=language-zh-Hans]')); };
  P.same(face().status, 'unloaded', 'Oort’s Chinese font waits until a text needs it');
  await list(); await look('the list of languages, in ' + document.documentElement.lang); P.same(texts, 1, 'one name in Chinese');
  document.querySelector('[data-id=language-zh-Hans]').click(); await P.until(() => document.documentElement.lang === 'zh-Hans'); await look('languages'); await P.press('b');
  for (const id of [...document.querySelectorAll('.side button')].map(b => b.dataset.id)) {
    document.querySelector(`.side [data-id="${id}"]`).click(); await P.until(() => document.querySelector(`.side [data-id="${id}"]`).hasAttribute('aria-current')); await look('Settings, ' + id);
    if (id === 'c-general') await P.shot('chinese-settings-' + FONT);
  }
  await oort.ask('settings.save'); while (oort.layers.length > 1) { oort.act('b'); await P.wait(150); }
  await look('the library'); await P.key('n', { ctrlKey: true }); await P.until(() => document.querySelector('.sheet')); await look('Add game'); await P.press('b');
  await P.key('f', { ctrlKey: true }); await P.until(() => document.querySelector('.find')); await P.host('compose', '设'); await look('search'); await P.shot('chinese-search-' + FONT); await P.host('compose', '');
  P.same(face().status, own ? 'loaded' : 'unloaded', 'Oort’s Chinese font');
  P.say(`${texts} texts, ${characters} characters, drawn by ${[...names].join(', ')}`);
});
