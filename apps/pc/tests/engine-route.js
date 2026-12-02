/* In the installed shell. Only the engine observations come from the bank. PC owner actions stay refused. */
async function* engineRoute(routes) {
  const top = () => oort.layers.at(-1), focus = () => document.activeElement?.dataset.id;
  const check = (ok, message) => { if (!ok) throw new Error(`${message}; screen=${top()?.el.dataset.screen}, focus=${focus()}`); };
  const waitFor = async (test, message) => {
    const start = performance.now();
    while (!test()) {
      check(performance.now() - start < 8000, message);
      await new Promise(resolve => setTimeout(resolve, 40));
    }
  };
  const key = (key, extra = {}) => document.activeElement.dispatchEvent(new KeyboardEvent('keydown', { key, bubbles: true, ...extra }));
  function expectRefusal() {
    const play = oort.sounds.play, cues = [];
    try {
      oort.sounds.play = cue => cues.push(cue);
      oort.act('a');
      check(cues.includes('deny'), 'PC refuses the unsupported owner action');
    } finally { oort.sounds.play = play; }
  }
  const checks = [
    ['Engine not detected', 'Switch keys missing'],
    ['Engine folder found', 'Engine up to date', 'Switch keys missing'],
    ['New builds blocked', 'Engine up to date', 'Switch keys missing', 'Build tools incomplete'],
    ['Checking the build environment…', 'Switch keys selected', 'Apple tools ready'],
    ['Engine folder found', 'Engine up to date', 'Switch keys selected', 'Apple tools ready'],
  ];
  key(',', { ctrlKey: true });
  const category = '[data-id="c-integrations"]';
  await waitFor(() => top().el.querySelector(category), 'Settings');
  top().el.querySelector(category).click();
  const entry = top().el.querySelector('[data-id="all-integrations"]');
  entry.focus(); entry.click();
  await waitFor(() => top().el.dataset.screen === 'integrations', 'All integrations');
  const catalog = top(), native = await oort.ask('integrations');
  check(!native.screens.some(s => s.id.endsWith('.switchGames')) && !catalog.el.querySelector('[data-id="switchGames"]'), 'PC offers no Mac engine');
  for (const route of ['firstBuild', 'withGame']) {
    const stages = routes[route], built = route === 'withGame';
    check(stages.length === checks.length, 'all five stages');
    catalog.receive(stages[0]);
    check(focus() === 'switchGames', 'engine row focused');
    oort.act('a');
    const detail = top();
    check(detail.el.dataset.screen === 'integrations.switchGames', 'engine detail opened from Settings');
    if (built) {
      check(focus() === 'next.browse', 'built game stays available');
      key('ArrowUp');
    }
    for (const [i, stage] of stages.entries()) {
      if (i) catalog.receive(stage);
      check(top() === detail && !detail.el.hidden, 'same mounted detail');
      const boxes = [...detail.el.querySelectorAll('.screen-box')];
      check(boxes.map(box => box.querySelector('h2').textContent).join('/') === 'Link/Verify/Continue', 'same three boxes');
      check(boxes[1].querySelector('.screen-status').textContent === checks[i][0], 'current status');
      for (const text of checks[i].slice(1)) check(boxes[1].textContent.includes(text), text);
      check(boxes[1].textContent.includes('Build tools incomplete') === (i === 2), 'outdated prerequisite removed');
      const expected = built || i === 0 ? 'link.manage' : 'next.manage';
      check(focus() === expected, 'settings stays reachable after the update');
      const rect = document.activeElement.getBoundingClientRect();
      check(rect.height > 0 && rect.top >= 0 && rect.bottom <= innerHeight + 1, 'focus visible in window');
      expectRefusal();
      check(top() === detail && focus() === expected, 'unsupported Mac settings action stays here');
      yield `engine-${route}-${['absent', 'detected', 'missing', 'checking', 'ready'][i]}`;
    }
    if (built) {
      key('ArrowDown'); check(focus() === 'next.browse', 'Continue reachable');
      expectRefusal(); check(top() === detail, 'no Switch library or Play on PC');
    }
    key('Escape'); check(top() === catalog && focus() === 'switchGames', 'back to source row');
  }
  catalog.receive(native);
  check(!catalog.el.querySelector('[data-id="switchGames"]'), 'native inventory restored');
  key('Escape'); check(focus() === 'all-integrations', 'back to Settings entry');
}

if (window.probe) probe(async P => {
  for await (const name of engineRoute(window.screenBank.engine)) {
    await P.shot(name); await P.say('ok', name);
  }
});
