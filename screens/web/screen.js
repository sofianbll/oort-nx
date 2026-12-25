import { controls, dot, h, icon } from './pieces.js';

const selector = id => `[data-id="${CSS.escape(id)}"]`;

export function translate(catalog, language, key, ...args) {
  let s = catalog[language]?.[key] ?? catalog.en[key] ?? key;
  if (typeof s === 'object') s = s[new Intl.PluralRules(language).select(args[0])] ?? s.other;
  // A quantity (%lld) is written as the language writes numbers; %@ is shown as it is.
  // A number in the hole (%2$@) says which value goes there: a language may put them in another order, or repeat one.
  let next = 0;
  return s.replace(/%(?:(\d+)\$)?(lld|@|d)/g, (_, place, kind) => {
    const value = args[place ? place - 1 : next++] ?? '';
    return kind !== '@' && typeof value === 'number' ? new Intl.NumberFormat(language).format(value) : value;
  }).replace(/ {2,}/g, ' ').trim();
}

export function screenWords(text, t, locale) {
  if (!text) return '';
  const args = [...(text.words ?? []).map(word => screenWords(word, t, locale)), ...(text.args ?? [])];
  if (text.date != null) {
    const date = typeof text.date === 'string' ? new Date(text.date) : new Date(Date.UTC(2001, 0, 1) + 1000 * text.date);
    args.push(new Intl.DateTimeFormat(locale, { dateStyle: 'medium', timeStyle: 'short' }).format(date));
  }
  if (text.count != null) args.unshift(text.count);
  return text.key === '%@' ? args[0] : t(text.key, ...args);
}

/** Render Screen nodes and the ordered hints supplied by the core. The host owns the effects and stack. */
export function screenLayer({ screen: initial, hints: initialHints, say, perform, question, go, deny, picture = icon }) {
  const { key, row } = controls(deny);
  let screen = initial, hints = initialHints;
  const el = h('section', { cls: 'screen-view', 'data-screen': screen.id, tabindex: '-1' });
  const focused = () => el.contains(document.activeElement) ? document.activeElement.dataset.id : null;
  const nodeFor = id => nodes.get(id);
  const nodes = new Map();

  function press(which, id = focused() ?? screen.initialFocus) {
    const node = nodeFor(id);
    const gesture = which === 'b' ? screen.back : node?.[which];
    if (!gesture) return deny(document.activeElement);
    const run = () => perform(gesture.intent, { screen, node });
    if (which === 'a' && node.question) return question(node.question, run);
    return run();
  }

  function control(node) {
    nodes.set(node.id, node);
    const title = say(node.title), about = say(node.about), sub = about || null;
    if (node.kind === 'button') {
      return key(title, () => press('a', node.id),
        { id: node.id, cls: node.question ? 'screen-pill danger' : 'screen-pill' });
    }
    const toggle = node.kind === 'toggle';
    const status = node.status && readStatus(node.status);
    const sw = node.on != null && h('span', { cls: 'sw', 'aria-hidden': 'true' });
    const chevron = !toggle && node.a?.intent?.intent === 'open' && icon('chevron');
    const item = row(h('strong', {}, node.icon && picture(node.icon), title), [status, sw, chevron].filter(Boolean),
      () => press('a', node.id), { id: node.id, cls: toggle ? 'screen-toggle' : 'screen-row',
        role: toggle ? 'switch' : null, checked: toggle ? node.on : null, sub });
    if (node.about?.whole) item.classList.add('screen-whole');
    if (!node.x) return item;
    item.setAttribute('aria-keyshortcuts', 'X');
    item.setAttribute('aria-description', say(node.x.title));
    const flip = h('button', { cls: 'screen-flip', type: 'button', tabindex: '-1', role: 'switch',
      'aria-label': title, 'aria-checked': node.on, onclick: () => {
        item.focus({ preventScroll: true });
        press('x', node.id);
      } }, h('span', { cls: 'sw', 'aria-hidden': 'true' }));
    sw.classList.add('screen-switch-space');
    return h('div', { cls: 'screen-item' }, item, flip);
  }

  const readStatus = status => h('span', { cls: 'screen-status' }, dot({
    neutral: 'screen-neutral', working: 'screen-working', attention: 'screen-attention',
  }[status.tone]), say(status.text));

  function draw(node) {
    switch (node.kind) {
      case 'section': return h('section', { cls: 'screen-section' },
        h('h2', {}, say(node.title)), node.items.map(draw), node.note && h('p', { cls: 'screen-quiet' }, say(node.note)));
      case 'box': return h('section', { cls: 'screen-box panel' }, h('h2', {}, say(node.title)), node.items.map(draw));
      case 'row': case 'toggle': case 'button': return control(node);
      case 'status': return readStatus(node.status);
      case 'facts': return h('div', { cls: 'screen-facts' }, node.texts.map(text => h('p', {}, say(text))));
      case 'text': case 'quiet': return h('p', { cls: node.kind === 'quiet' ? 'screen-quiet' : null }, say(node.text));
    }
  }

  const content = () => {
    nodes.clear();
    return [h('h1', {}, say(screen.title)),
      h('div', { cls: 'scroll screen-content' }, screen.lead && h('p', { cls: 'screen-lead' }, say(screen.lead)), screen.blocks.map(draw))];
  };
  el.append(...content());
  return {
    el, page: true, draw: content,
    update(next, nextHints) { screen = next; hints = nextHints; },
    focus() {
      const item = screen.initialFocus ? el.querySelector(selector(screen.initialFocus)) : el;
      item?.focus({ preventScroll: true });
      item?.scrollIntoView({ block: 'nearest' });
    },
    move(dir, element) {
      if (dir !== 'up' && dir !== 'down') return true;
      const at = screen.focusOrder.indexOf(element.dataset.id);
      const id = screen.focusOrder[at + (dir === 'down' ? 1 : -1)];
      const next = id && el.querySelector(selector(id));
      if (next) go(next);
      return true;
    },
    actions: { a: () => press('a'), b: () => press('b'), x: () => press('x') },
    hints() {
      const bar = hints[focused() ?? this.keep] ?? hints[''];
      const items = list => list.map(({ key, gesture }) => [key, say(gesture.title), () => press(key)]);
      return [items(bar.left), items(bar.right)];
    },
  };
}
