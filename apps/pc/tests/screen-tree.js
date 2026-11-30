/* The reviewed Mac tree, checked against the real DOM renderer and the same frozen Screen fixtures. */
probe(async P => {
  const { screenLayer, screenWords, translate } = await import('/gen/screen.js');
  const { screens, fr, words } = window.screenBank;
  const say = text => screenWords(text, (key, ...args) => translate(words, 'fr', key, ...args), 'fr');
  const plain = text => text.replaceAll('\u00a0', ' ');
  const equal = (got, expected, path) => {
    if (typeof expected === 'string') return plain(got || '') === plain(expected) ? [] : [path];
    if (expected == null || typeof expected !== 'object') return got === expected ? [] : [path];
    if (got == null || Object.keys(got).length !== Object.keys(expected).length) return [path];
    return Object.keys(expected).flatMap(key => equal(got[key], expected[key], `${path}.${key}`));
  };
  const read = element => {
    const pieces = [], texts = [];
    const roles = [
      ['.screen-view>h1', 'screen'], ['.screen-lead', 'lead'], ['.screen-section>h2', 'heading'],
      ['.screen-box>h2', 'card'], ['.screen-quiet', 'quiet'], ['.row strong', 'row'], ['.screen-whole small', 'body'],
      ['.row small', 'about'], ['.screen-status', 'status'], ['.screen-pill', 'button'], ['p', 'body'],
    ];
    const order = new Map();
    for (const el of element.querySelectorAll('h1,h2,p,strong,small,.screen-status,.screen-pill,[role=switch]')) {
      if (el.matches('.row[role=switch]')) continue; // The row text precedes its switch in the trace.
      const role = roles.find(([selector]) => el.matches(selector))?.[1];
      const label = el.cloneNode(true);
      label.querySelectorAll('[aria-hidden=true]').forEach(icon => icon.remove());
      const text = label.textContent.trim();
      if (role) texts.push(el.matches('.screen-whole small') ? { role, text, whole: true } : { role, text });
      switch (role) {
        case 'row': {
          const row = el.closest('.row'), about = row.querySelector('small')?.textContent;
          order.set(row.dataset.id, pieces.length);
          pieces.push(about ? { piece: 'row', text, about } : { piece: 'row', text });
          if (row.matches('[role=switch]')) pieces.push({ piece: 'switch', on: row.getAttribute('aria-checked') === 'true' });
          break;
        }
        case 'status': {
          const tone = ['neutral', 'working', 'attention'].find(tone => el.querySelector(`.dot.screen-${tone}`));
          pieces.push({ piece: 'dot', text, tone });
          break;
        }
        case 'button':
          order.set(el.dataset.id, pieces.length);
          pieces.push(el.classList.contains('danger') ? { piece: 'pill', text, destructive: true } : { piece: 'pill', text });
          break;
        default:
          if (el.matches('[role=switch]')) pieces.push({ piece: 'switch', on: el.getAttribute('aria-checked') === 'true' });
      }
    }
    return { pieces, texts, order };
  };
  const identity = intent => [intent.intent, intent.id].filter(Boolean).join(' ');
  function check(screen, reference) {
    const intents = [], questions = [];
    const nodes = screen.blocks.flatMap(block => block.items ?? []);
    const bar = id => {
      const node = nodes.find(n => n.id === id);
      return { left: [{ key: 'b', gesture: screen.back }],
        right: ['x', 'a'].flatMap(key => node?.[key] ? [{ key, gesture: node[key] }] : []) };
    };
    const hints = Object.fromEntries(['', ...screen.focusOrder].map(id => [id, bar(id || screen.initialFocus)]));
    const go = el => el.focus({ preventScroll: true });
    const layer = screenLayer({ screen, hints, say, go, deny: () => {}, perform: intent => intents.push(identity(intent)),
      question: (question, run) => { questions.push(question); run(); } });
    layer.el.classList.add('layer');
    document.body.append(layer.el);
    try {
      layer.focus();
      const initial = document.activeElement.dataset.id;
      const { pieces, texts, order } = read(layer.el), walked = [], shownHints = [];
      for (let i = 0; i < order.size; i++) layer.move('up', document.activeElement);
      for (let i = 0; i < order.size; i++) {
        const focused = document.activeElement;
        const [left, right] = layer.hints();
        const readHint = hints => hints.map(([key, title]) => `${key} ${title}`);
        shownHints.push({ left: readHint(left), right: readHint(right) });
        const row = { piece: order.get(focused.dataset.id) };
        for (const action of ['x', 'a']) {
          const before = intents.length;
          if (action === 'a') focused.click(); else layer.actions.x();
          if (intents.length !== before) row[action] = { title: right.find(h => h[0] === action)?.[1], intent: intents.at(-1) };
        }
        if (questions.length) {
          const q = questions.pop();
          row.question = [say(q.title), say(q.message), ...q.choices.map(c => `${c.role} ${say(c.title)}`)];
          row.questionFocus = q.focus;
        }
        walked.push(row);
        layer.move('down', focused);
      }
      layer.actions.b();
      const structure = { back: { title: layer.hints()[0][0][1], intent: intents.at(-1) }, focus: walked, pieces, texts };
      if (initial) structure.initialFocus = walked.findIndex(f => f.piece === order.get(initial));
      return equal({ screen: screen.id, structure, hints: shownHints }, reference, screen.id);
    } finally {
      layer.el.remove();
    }
  }
  for (const [name, bank] of Object.entries(screens)) {
    for (const [i, screen] of bank.entries()) {
      const mismatches = check(screen, fr[name][i]);
      P.same(mismatches.slice(0, 8), [], `${name} ${screen.id}: DOM, focus, gestures and hints`);
    }
  }
  const red = structuredClone(screens['steam-on'][0]);
  red.blocks[0].items[0].status.tone = 'attention';
  P.ok(check(red, fr['steam-on'][0]).length > 0, 'a wrong status dot fails the tree comparison');
});
