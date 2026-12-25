import { ICONS } from './names.js';

export const shown = kids => kids.flat(3).filter(x => x != null && x !== false && x !== 0);
export const fill = (e, ...kids) => e.replaceChildren(...shown(kids));
export const h = (tag, props = {}, ...kids) => {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) {
    if (v == null || v === false && !k.startsWith('aria-')) continue;
    if (k.startsWith('aria-')) e.setAttribute(k, String(v)); else if (k.startsWith('on')) e.addEventListener(k.slice(2), v); else if (k === 'style') e.style.cssText = v; else e.setAttribute(k === 'cls' ? 'class' : k, v === true ? '' : v);
  }
  e.append(...shown(kids));
  return e;
};
export const icon = name => h('i', { cls: 'icon', 'aria-hidden': 'true' }, String.fromCodePoint(parseInt(ICONS[name] || 'E88E', 16)));
export const glyph = char => h('i', { cls: 'icon', 'aria-hidden': 'true' }, char);
export const dot = cls => h('i', { cls: 'dot ' + cls, 'aria-hidden': 'true' });

export const controls = deny => ({
  key: (label, act, { ic, cls = '', off, id, aria, pressed } = {}) => h('button', { cls: 'key ' + cls, 'aria-disabled': off ? true : null, 'aria-pressed': pressed, 'data-id': id, 'aria-label': aria, onclick: e => off ? deny(e.currentTarget, off === true ? '' : off) : act(e) }, ic && icon(ic), label && h('span', {}, label)),
  row: (what, value, act, o = {}) => h(o.range ? 'div' : 'button', {
    cls: 'row ' + (o.cls || ''), 'data-id': o.id, 'data-help': o.help, 'data-idle': !act && !o.range, 'data-pick': o.pick, lang: o.lang,
    role: o.range ? 'slider' : o.role, tabindex: o.range ? '0' : null,
    'aria-checked': o.checked, 'aria-disabled': o.off ? true : null, 'aria-label': o.range ? what : o.aria,
    'aria-valuemin': o.range?.min, 'aria-valuemax': o.range?.max, 'aria-valuenow': o.range?.value, 'aria-valuetext': o.range?.text,
    onclick: e => o.off ? deny(e.currentTarget, o.off === true ? '' : o.off) : act && act(e.currentTarget)
  }, o.ic && icon(o.ic), h('span', { cls: 'what' }, what, o.sub && h('small', {}, o.sub)), value && h('span', { cls: 'value' }, value)),
});
