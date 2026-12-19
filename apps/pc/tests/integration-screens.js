/* French screenshots in the installed WebView2. This probe also runs in headless Chromium. No game is started. */
probe(async P => {
  const ask = oort.ask;
  const current = () => document.querySelector('.screen-view:not([hidden])');
  await P.host('move', 1, 1);
  await P.integrations();
  const shot = (name, hints = document.querySelector('#hints')) => {
    P.same(hints.querySelector('.hint .badge')?.textContent, 'esc', `${name}: the Mac keyboard label for Back`);
    return P.shot(name);
  };
  const row = id => current()?.querySelector(`[data-id="${id}"]`);
  const open = async id => {
    row(id).focus(); await P.press('a');
    await P.until(() => current()?.dataset.screen === `integrations.${id}`, 5000, `detail: ${id}`);
  };
  const shown = (el, phrase) => {
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
    for (let text; (text = walker.nextNode());) {
      if (!text.textContent.replaceAll('\u00a0', ' ').includes(phrase)) continue;
      const range = document.createRange(); range.selectNode(text);
      const rects = [...range.getClientRects()], clip = text.parentElement.closest('.screen-content')?.getBoundingClientRect();
      return rects.length && rects.every(r => r.left >= (clip?.left ?? 0) && r.right <= (clip?.right ?? innerWidth) &&
        r.top >= (clip?.top ?? 0) && r.bottom <= (clip?.bottom ?? innerHeight));
    }
    return false;
  };
  if (!(await ask('steam')).found) {
    await open('steam');
    P.ok(shown(current(), 'Introuvable'), 'Steam absent in Verify');
    await shot('steam-missing');
    return;
  }
  await P.press('b');
  P.same(document.querySelector('.list .screen-settings-group h2')?.textContent, 'Jeux', 'the Mac heading above All integrations');
  await shot('settings');
  document.querySelector('.list [data-id="all-integrations"]').click();
  await P.until(current);
  P.same(P.id(), 'steam', 'Steam focused on the list');
  P.ok(shown(current(), 'rien d’autre ne quitte cet ordinateur'), 'the full consent is visible before enabling');
  await shot('list');
  await open('steam');
  P.same(P.id(), 'next.browse', 'Open Steam games focused');
  P.ok(shown(current(), '3 jeux'), 'three fictional Steam games');
  await shot('steam'); await P.press('b'); await P.press('x');
  await P.until(() => current()?.querySelector('[data-id="steam"] ~ [aria-checked=false]'), 5000, 'Steam switched off');
  await open('steam'); await shot('steam-off'); await P.press('b'); await P.press('x');
  await P.until(() => current()?.querySelector('[data-id="steam"] ~ [aria-checked=true]'), 5000, 'Steam switched back on');
  await open('prog'); await shot('programs'); await P.press('b');
  await open('online'); await shot('online-off'); await P.press('a');
  await P.until(() => row('link.switch')?.getAttribute('aria-checked') === 'true', 5000, 'online switched on');
  await shot('online-on');
  const clear = row('verify.clear');
  clear.focus(); await P.press('a');
  const dialog = await P.until(() => document.querySelector('[role=alertdialog]'));
  P.alert(dialog, clear, 'Annuler', 'Integrations confirmation');
  await P.key('x');
  P.ok(dialog.contains(document.activeElement) && P.focus() === 'Annuler', 'a page shortcut leaves focus on Cancel');
  P.ok(shown(dialog, 'Tes images restent.'), 'the whole confirmation is visible');
  await shot('question', dialog.querySelector('.screen-dialog-hints'));
  P.same(document.querySelectorAll('#hints .hint').length, 0, 'only the confirmation shows hints');
  await P.press('b');
  P.same(P.id(), 'verify.clear', 'Cancel restores the opening row');
  P.ok(document.querySelector('#hints .hint .badge'), 'the page hints return');
  await P.press('b'); await P.press('x');
  await P.until(() => current()?.querySelector('[data-id="online"] ~ [aria-checked=false]'), 5000, 'online switched back off');
  while (oort.layers.length > 1) await P.press('b');
  await P.key('k', { ctrlKey: true });
  await P.until(() => document.querySelector('.menu [data-id="activity"]')).then(b => b.click());
  const activity = await P.until(() => document.querySelector('.sheet [data-id="steam"]'));
  activity.focus(); activity.click();
  await P.until(current);
  P.same(current().dataset.screen, 'integrations', 'Activity goes straight to Integrations');
  await shot('activity');
  await P.press('b'); P.same(P.id(), 'steam', 'Activity restores its row');
});
