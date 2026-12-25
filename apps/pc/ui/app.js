/* Oort NX for Windows and Linux: the screens. What the app knows and decides is in oort-core; this file draws it. */
import { STRINGS, GAME_WORDS } from './gen/strings.js';
import { PALETTES } from './gen/names.js';
import { cloud as makeCloud } from './cloud.js';
import { sounds as makeSounds } from './sound.js';
import { still, focusable, nearest, controller, padName } from './gen/nav.js';
import { handOf, stepper as wheelOf, swiper } from './gen/input.js';
import { languageFor } from './language.js';
import { menuOf } from './menu.js';
import { arrange } from './answers.js';
import { KINDS, KIND_NAMES, padKind, kindNames, liveOf } from './pads.js';
import { padMap } from './padview.js';
import { removal } from './removal.js';
import { gameWord } from './gen/words.js';
import { controls as pieces, dot, fill, glyph, h, icon, shown } from './gen/pieces.js';
import { screenLayer, screenWords as sayScreen, translate } from './gen/screen.js';

const T = window.__TAURI__, root = document.documentElement, $ = (s, r = document) => r.querySelector(s);
const invoke = (name, args) => T.core.invoke(name, args);
/* One question at a time, so an answer never overtakes a later change. Sounds do not wait in line, nor does an undone removal:
   a window that closes behind a slow disk would still take the program away. */
let line = Promise.resolve();
export const ask = (method, params = {}) => method === 'sound' || method === 'programs.stay' ? invoke('core', { method, params }) : line = line.catch(() => {}).then(() => invoke('core', { method, params }));

/* ---------- Texts ---------- */
let V = {}, language = 'en';
const t = (key, ...args) => translate(STRINGS, language, key, ...args);
/* A name a game's manifest gives one of its settings: in the player's language when it is a known one, else as it is. */
const word = text => gameWord(GAME_WORDS[language], text);
const duration = s => {
  if (s < 60) return s > 0 ? t('Under a minute') : '—';
  const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60);
  return h ? t('%lld h %lld min', h, m) : t('%lld min', m);
};
const percent = v => new Intl.NumberFormat(language, { style: 'percent' }).format(v);
/* A setting's choice in words. Automatic says which language it is, in the language shown: "Automatic (German)". */
const optionText = (id, o) => id === 'appLanguage' && o.value === 'auto'
  ? t('Automatic (%@)', new Intl.DisplayNames([language], { type: 'language' }).of(V.automaticLanguage.split('-')[0])) : t(o.label);
const day = s => s == null ? t('Never') : new Intl.DateTimeFormat(language, { dateStyle: 'medium' }).format(new Date(s * 1000));
const reasons = {
  'inputs-missing': () => t('Choose the files this game needs first.'), 'prepare-first': () => t('Get this game ready first.'),
  'program-missing': () => t('The program was not found.'), 'unsupported-placing': () => t('Copy this game’s files into its folder. Oort NX checks again when you come back.'),
  'unsupported-download': () => t('This game needs a file its project downloads. Choose it in Files, or open the project.'), 'option-required': () => t('Turn on the required choice first.'),
  'already-preparing': () => t('A game is getting ready. Wait until it is done, or cancel it.'), 'already-open': () => t('Use the Oort NX window that is open, or quit it first.'),
  start: () => t('The program did not start. Check that it is still there, then try again.'), 'start-denied': () => t('This computer does not let Oort NX start this program. Check its permissions.'),
  'start-elevation': () => t('This program asks to run as administrator, which Oort NX does not do. Turn that off in its properties, or start it yourself.'),
  'game-missing': () => t('This game is no longer in your library.'), disk: () => t('Oort NX could not save its files. Check the free space on this computer.'),
  'core-start': () => t('Oort NX could not start its core. Your antivirus may have blocked or moved it: check, then try again.'), 'core-reply': () => t('Oort NX lost its place and started again. Try once more.'),
  'disk-full': () => t('Free at least 1 GB on this game’s drive.'), 'config-unreadable': () => t('This game’s settings file could not be read. It was left as it is.'),
  'config-place': () => t('This game’s settings file is outside its own folders. Nothing was written.'), 'manifest-json': () => t('This game’s recomplauncher.json could not be read.'),
  'manifest-format': () => t('This game’s recomplauncher.json is for a newer launcher.'), 'manifest-unreadable': () => t('This game’s recomplauncher.json could not be read.'),
  'folder-missing': () => t('Folder unavailable'), 'folder-closed': () => t('Could not read this folder'), 'already-playing': () => t('A game is already running.'),
  'input-kind': () => t('This game does not take this kind of file.'), 'input-check': () => t('This is not the copy this game asks for.'), 'input-twice': () => t('This file is already chosen for this game.'),
  picture: () => t('This file is not a picture Oort NX can show. Choose a PNG, JPEG or WebP.'),
  'steam-missing': () => t('Steam is not installed on this computer.'), 'steam-refused': () => t('Steam did not receive the request. Try again.'), 'steam-not-started': () => t('The game did not start. Check Steam, then try again.'), 'steam-gone': () => t('Steam no longer has this game installed.'),
  'shortcut-network': () => t('This shortcut opens a program on the network. Copy the program to this computer, then choose it.'),
  'steam-off': () => t('Turn on Steam to add the games it installed.'), 'steam-link': () => t('This link does not open a game Steam installed on this computer.'),
  online: () => t('No answer from the network. Try again later.'), 'online-slow': () => t('The service is asked too much. Try again in a few minutes.'), 'online-off': () => t('Turn on game information online first.'), 'online-none': () => t('Type a name to look for.'),
  'program-known': () => t('This game is already in your library.'), 'core-lost': () => t('Oort NX lost its place and started again. Try once more.'), pin: () => t('Wrong code.'), 'pin-shape': () => t('Use four digits.'),
};
/* A code the page does not know is never shown as it is: the player gets a sentence, the console keeps the code. */
const because = e => { const run = reasons[String(e)]; if (!run) console.warn('oort:', e); return run ? run() : t('That did not work. Try again.'); };

/* ---------- Small pieces ---------- */
const artURL = (g, kind) => T.core.convertFileSrc(`${g.id}/${kind}`, 'oort-art').replace(/%2F/gi, '/') + '?' + (g.art || 0);
const deny = (el, why) => { S.play('deny', el); if (why) notice(why); };
const { key, row } = pieces(deny);
let noticed = 0;
const notice = text => { clearTimeout(noticed); helpText(text); noticed = setTimeout(() => helpText(null), 6000); };
const helpText = text => { const p = $('.help', top()?.el); if (p) p.textContent = text ?? document.activeElement?.dataset?.help ?? ''; else if (text) note(text); };

/* ---------- Sound and cloud ---------- */
const S = makeSounds(ask), C = makeCloud($('#cloud'));
const css = n => getComputedStyle(root).getPropertyValue(n).trim();

const apply = v => {
  const before = V;
  V = v; language = STRINGS[v.language] ? v.language : 'en';
  root.lang = language; root.dataset.palette = v.palette; root.dataset.mode = (PALETTES.find(p => p[0] === v.palette) || [])[2] || 'dark';
  root.style.setProperty('--zoom', v.zoom);
  root.toggleAttribute('data-still', v.reduceMotion || still.matches);
  S.set(v);
  C.set({ moves: v.animated && !root.hasAttribute('data-still'), colors: [css('--glyph'), css('--sun'), '#fff'] });
  requestAnimationFrame(() => document.querySelectorAll('.tabs').forEach(pill));
  if (before.language && before.language !== v.language) for (const l of layers) l.redraw && l.redraw();
  hints();
};
still.addEventListener('change', () => apply(V));

/* ---------- Layers ---------- */
const layers = [], host = $('#layers');
const top = () => layers[layers.length - 1];
const push = layer => {
  // Opened from the notice: the screen under it keeps its own place, not the notice's.
  if (removing.focused()) removing.leave();
  const under = top(); endNote();
  if (under) { under.keep = document.activeElement?.dataset?.id ?? null; under.kept = document.activeElement; under.el.inert = true; if (!layer.over) for (const l of layers) l.el.hidden = true; }
  layer.el.classList.add('layer'); layers.push(layer); host.append(layer.el); settle(); (layer.focus || first)(layer); return layer;
};
/* Under a page nothing shows; a panel shows the page it is over. */
const uncover = () => { for (const l of [...layers].reverse()) { l.el.hidden = false; if (!l.over) break; } };
const pop = () => {
  if (layers.length < 2) return;
  endNote(); const gone = layers.pop(); gone.el.remove(); gone.gone && gone.gone();
  const now = top(); now.el.inert = false;
  uncover();
  now.back ? now.back() : restore(now); settle();
};
/* Takes a layer away wherever it is: the ones above stay, with what the player does there. */
const drop = layer => {
  if (layer === top()) return pop();
  const i = layers.indexOf(layer);
  layers.splice(i, 1); layer.el.remove(); layer.gone?.();
  uncover(); settle();
};
const first = layer => (focusable(layer.el)[0])?.focus({ preventScroll: true });
/* Close Game takes the place of Options while a game runs, and gives it back. */
const TWIN = { close: 'options', options: 'close' };
const restore = (layer, reveal = layer.integration || layer.aside) => {
  const find = id => id && layer.el.querySelector(`[data-id="${CSS.escape(id)}"]`), same = find(layer.keep) || find(TWIN[layer.keep]);
  const e = same || (layer.kept?.isConnected ? layer.kept : null);
  if (!e) return (layer.focus || first)(layer);
  e.focus({ preventScroll: true });
  if (reveal) e.scrollIntoView({ block: 'nearest' });
};
/* Tabs and pages that do not all fit scroll sideways: the one chosen stays in sight. */
const showPage = layer => $('.side [aria-current]', layer.el)?.scrollIntoView({ block: 'nearest', inline: 'center' });
const settle = () => {
  const layer = top(), page = layers.some(l => l.page);
  root.classList.toggle('page', page);
  const art = [...layers].reverse().find(l => !l.over)?.art?.() || null;
  root.classList.toggle('art', !!art && !V.keepCloud); root.classList.toggle('busy', home === 'collection' && layers.length > 0);
  if (art && !V.keepCloud) $('#art').style.backgroundImage = `url("${art}")`;
  C.set({ awake: !page && !(art && !V.keepCloud) && !layers.some(l => l.launch) });
  $('#hints').classList.toggle('veil', !!layer.over);
  // Drawn while out of sight, the tabs have no width to mark.
  requestAnimationFrame(() => layer.el.querySelectorAll('.tabs').forEach(pill));
  showPage(layer);
  removing.tick();
  hints();
};
/* A redraw keeps the current row unless navigation names the next row. */
const again = (layer, draw, requestedFocus) => {
  const active = document.activeElement;
  const current = layer.el.contains(active) ? active.dataset.id : layer.keep;
  const at = [...layer.el.querySelectorAll('.list,.detail,.scroll,.side')].map(e => e.scrollTop);
  fill(layer.el, draw());
  [...layer.el.querySelectorAll('.list,.detail,.scroll,.side')].forEach((e, i) => { e.scrollTop = at[i] || 0; });
  layer.keep = requestedFocus === undefined ? current : requestedFocus;
  showPage(layer);
  // A panel can be drawn again while its list still slides: the row chosen is brought back into view.
  if (layer === top()) restore(layer, requestedFocus != null || layer.integration || layer.aside);
  hints();
};

/* ---------- Hints: the buttons in hand, and only what works now ---------- */
let pad = null, plugged = [], prompts = {}, version = '', system = '', abilities = [], homeSeen = false;
const keyCaps = { a: '⏎', x: 'X', y: 'Y', lb: 'Q', rb: 'E', lt: 'Home', rt: 'End', ls: 'Ctrl F', rs: 'F3', view: 'V', menu: 'Ctrl O', home: 'Ctrl K', move: '← →' };
const backKey = () => t('esc');
/* The last thing used: its names are on the hints, whatever else is plugged in. A finger has no buttons to name. */
const hand = handOf(now => { root.dataset.hand = now; hints(); top()?.handChanged?.(); });
root.dataset.hand = hand.now;
const inPad = () => hand.now === 'pad' && pad;
const padNames = (style, name = '') => style === 'playstation' && /dualshock|05c4|09cc/i.test(name) ? { ...prompts.playstation, view: 'Share' } : prompts[style] || {};
const badgeText = b => {
  if (inPad()) return padNames(V.buttonNames === 'automatic' ? pad.brand : V.buttonNames, pad.name)[b];
  return b === 'b' ? backKey() : keyCaps[b];
};
const badge = b => h('span', { cls: 'badge', 'aria-hidden': 'true' }, badgeText(b) || b.toUpperCase());
/* Windows keeps an Xbox controller's Home for itself: it is named once it was seen, and + held does the same. */
const hasHome = () => !inPad() || homeSeen || pad.brand !== 'xbox';
const menuHint = () => hasHome() ? ['home', t('Control center'), openMenu, inPad() && t('Hold: %@', t('Settings'))] : ['menu', t('Hold: %@', t('Control center')), openMenu];
/* What A does on what has the focus, in a word; nothing where A does nothing. */
const aHint = () => {
  const e = document.activeElement;
  if (!e || !top()?.el.contains(e) || e.getAttribute('aria-disabled') === 'true' || e.hasAttribute('data-idle') || e.matches('input,.about,.box')) return null;
  return e.slides ? ['move', t('Change')] : e.step || ['switch', 'radio'].includes(e.getAttribute('role')) && !e.hasAttribute('data-pick') ? ['a', t('Change')] : e.matches('.key,[data-pick]') ? ['a', t('Select')] : e.dataset.id === 'leaving' ? ['a', t('Undo')] : ['a', t('Open')];
};
const hints = () => {
  const bar = $('#hints'), layer = top();
  document.querySelectorAll('[data-badge]').forEach(e => { e.textContent = badgeText(e.dataset.badge) || ''; });
  if (!layer) return bar.replaceChildren();
  // Turned off, the hints still leave a way back and the menu to a mouse, a finger or a keyboard.
  const keep = list => V.hints ? list : inPad() ? [] : list.filter(x => x && x[2] && (x[0] === 'b' || x[0] === 'home'));
  const render = target => {
    const entries = (removing.focused() ? [[['b', t('Back'), () => act('b')]], [['a', t('Undo'), () => act('a')]]] : layer.hints?.() ?? [[], []]).map(list => keep(list).filter(Boolean));
    target.replaceChildren(...entries.map(list => h('div', {}, list.map(([b, label, run, sub]) =>
      h(run ? 'button' : 'span', { cls: 'hint', tabindex: run ? '-1' : null, onclick: run },
        badge(b), h('span', {}, label, sub && h('small', {}, sub)))))));
  };
  bar.classList.toggle('screen-hints', !!layer.integration);
  if (layer.dialogHints) {
    bar.replaceChildren();
    render(layer.dialogHints);
  } else render(bar);
};

/* A hint pressed with the mouse acts for where the player is: it never takes the focus, which says where Back goes. */
$('#hints').addEventListener('mousedown', e => e.preventDefault());

/* The controller in hand, else the ones plugged in: WebView2 sees a controller only once a button was pressed. */
const padText = () => {
  const one = plugged.length === 1 || !pad ? plugged[0] : padName(pad.name) || plugged[0];
  return one ? one + (plugged.length > 1 ? ` +${plugged.length - 1}` : '') : t('No controllers connected');
};
const padLabel = () => h('span', { cls: 'padname', role: 'status', 'aria-label': padText() }, icon('gamepad'), h('span', {}, padText()));
const padChanged = () => document.querySelectorAll('.padname').forEach(e => { e.replaceWith(padLabel()); });

/* ---------- Moving and pressing ---------- */
const go = e => { e.focus({ preventScroll: true }); e.scrollIntoView({ block: 'nearest', inline: 'nearest', behavior: root.hasAttribute('data-still') ? 'instant' : 'smooth' }); S.move(e); };
const move = dir => {
  const layer = top(), a = document.activeElement;
  if (!layer || layer.launch && !focusable(layer.el).length) return;
  if (!a || !layer.el.contains(a)) return restore(layer);
  if (layer.move && layer.move(dir, a)) return;
  if (a.matches('input') && (dir === 'left' || dir === 'right')) return;
  const e = nearest(a, focusable(layer.el), dir);
  if (e) go(e); else S.play('deny', a);
};
const act = name => {
  const layer = top();
  // On the notice, asked for with Tab: A undoes, the rest gives the screen its focus back.
  if (removing.focused()) {
    if (name === 'a') return removing.undo();
    removing.leave(); hints();
    if (['up', 'down', 'left', 'right', 'b'].includes(name)) return S.play('back');
  }
  if (['up', 'down', 'left', 'right'].includes(name)) return move(name);
  if (name === 'a') {
    const e = document.activeElement;
    if (!e || !layer.el.contains(e)) return restore(layer);
    e.classList.add('down'); setTimeout(() => e.classList.remove('down'), 110);
    return layer.actions?.a ? layer.actions.a(e) : e.click();
  }
  if (name === 'b') return layer.actions?.b ? layer.actions.b() : layers.length > 1 ? (S.play('back'), pop()) : null;
  if (layer.actions?.[name]) return layer.actions[name]();
  if (name === 'home' && isPage(layer)) return openMenu();
};
/* A page of the app: not a question, a search, the first steps or a game being started. */
const isPage = (layer = top()) => !!layer && !layer.over && !layer.launch && !layer.guide;
const zoom = async d => { const row = (await ask('settings')).categories.flatMap(c => [...c.rows, ...c.subjects.flatMap(x => x.rows)]).find(r => r.id === 'interfaceZoom'); await ask('settings.set', { id: row.id, value: d ? Math.min(row.max, Math.max(row.min, row.value + d * row.step)) : row.default }); apply((await ask('settings.save', { id: row.id })).view); };
/* With Ctrl, what the Mac app does with ⌘. */
const shortcuts = { f: () => act('ls'), k: () => act('home'), o: () => act('menu'), d: () => act('x'), ',': () => openSettings(), n: () => openAdd(), Enter: () => top().play?.(), '+': () => zoom(1), '=': () => zoom(1), '-': () => zoom(-1), 0: () => zoom(0) };
/* While a word is being composed (Chinese, Japanese), Enter, Escape and the arrows choose in the list of the system's
   keyboard: no field and no page may take them. WebKit ends the word before it sends the key that did, with the code 229. */
let composing = null;
addEventListener('compositionstart', e => { composing = e.target; }, true);
addEventListener('compositionend', () => { composing = null; }, true);
addEventListener('keydown', e => {
  if (!e.isComposing && e.keyCode !== 229 && (!composing || composing !== document.activeElement)) return;
  hand.keys(); e.stopImmediatePropagation();
}, true);
addEventListener('keydown', e => {
  if (e.altKey || e.metaKey) return;
  const typing = e.target.matches?.('input');
  if (!['Control', 'Shift'].includes(e.key)) hand.keys();
  const arrows = { ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right' };
  const letters = { x: 'x', y: 'y', q: 'lb', e: 'rb', v: 'view', m: 'menu', h: 'home' }, others = { Escape: 'b', F3: 'rs', Home: 'lt', End: 'rt' };
  if (e.key === 'Tab' && removing.shown()) { e.preventDefault(); if (removing.focused()) removing.leave(); else toNotice(); return hints(); }
  if (e.ctrlKey) {
    // In a field, Ctrl Z is the field's.
    if (e.key.toLowerCase() === 'z') return typing || e.shiftKey || e.repeat || !removing.undo() ? null : e.preventDefault();
    const run = shortcuts[e.key.length === 1 ? e.key.toLowerCase() : e.key];
    if (run && !e.repeat) { e.preventDefault(); if (isPage() || 'fk'.includes(e.key.toLowerCase())) run(); }
    return;
  }
  if (e.target.rangeEnd && (e.key === 'Home' || e.key === 'End')) { e.preventDefault(); return e.target.rangeEnd(e.key === 'End'); }
  if (arrows[e.key]) { if (typing && (e.key === 'ArrowLeft' || e.key === 'ArrowRight')) return; e.preventDefault(); return act(arrows[e.key]); }
  if (e.key === 'F11') { e.preventDefault(); return abilities.includes('fullscreen') && setFullscreen(!full); }
  if (others[e.key] && !(typing && others[e.key] !== 'b' && e.key !== 'F3')) { e.preventDefault(); return act(others[e.key]); }
  if (!typing && !e.repeat && letters[e.key.toLowerCase()]) { e.preventDefault(); act(letters[e.key.toLowerCase()]); }
});
/* From a finger lifted to its click, in milliseconds. */
const PRESS = 120;
/* The game chosen when a press began: a click chooses, a click on the chosen game opens it. */
let chosen = null;
addEventListener('pointerdown', e => { chosen = selected; const b = e.target.closest('button,[role=slider]'); if (b) S.play('select', b); }, true);
addEventListener('pointermove', e => { if (!e.buttons) hand.move(e); }, { passive: true });
/* What is drawn for a mouse or a finger is drawn once the press is over: what is pressed stays where it is. */
for (const kind of ['pointerup', 'pointercancel']) addEventListener(kind, e => hand.lifted(e, f => setTimeout(f, e.pointerType === 'touch' ? PRESS : 0)), true);
addEventListener('click', e => { if (!e.detail && e.isTrusted) S.play('select', document.activeElement); }, true);
/* Rows follow the pointer, except while the player types in the file picker: on a row, letters are commands. The shelf, the grid and the list of pages do not: they only show it, so nothing slides under it
   and the line marked is the page shown. */
addEventListener('mouseover', e => { if (!e.movementX && !e.movementY || hand.now === 'pad' || document.activeElement?.matches('.files input')) return; const b = e.target.closest('.row,.found .tile,.orb,.pills .key'); if (b && b !== document.activeElement && top()?.el.contains(b) && !b.closest('.holding')) b.focus({ preventScroll: true }); });
addEventListener('focusin', e => { const layer = top(); if (layer?.el.contains(e.target)) { layer.onfocus && layer.onfocus(e.target); const p = $('.help', layer.el); if (p) p.textContent = e.target.dataset.help || ''; hints(); } });
/* A right click, a long press, the keyboard's menu key: the options of what is under it. */
addEventListener('mousedown', e => {
  // Focusing a tile scrolls the shelf before the context-menu event can name the pressed tile.
  if (e.button === 2 && e.target.closest('.shelf .tile,.grid .tile')) e.preventDefault();
});
addEventListener('contextmenu', e => { if (e.target.closest('input')) return; e.preventDefault(); if (isPage()) top().context?.(e.target); });
/* The shelf: a wheel or a finger goes from game to game. */
const turnShelf = d => isPage() && top().slide?.(d), wheel = wheelOf(turnShelf), swipe = swiper(turnShelf, () => top()?.pitch?.() || Infinity);
let swiped = false;
addEventListener('wheel', e => { if (e.ctrlKey || !isPage() || !top().slide?.(0)) return; hand.down({ pointerType: 'mouse' }); wheel(e); }, { passive: true });
addEventListener('pointerdown', e => { swiped = false; if (e.pointerType === 'touch' && e.isPrimary && isPage() && top().slide?.(0)) swipe.down(e.clientX, e.pointerId); }, true);
addEventListener('pointermove', e => { if (e.pointerType === 'touch') swipe.move(e.clientX, e.pointerId); }, { passive: true });
for (const kind of ['pointerup', 'pointercancel']) addEventListener(kind, e => { if (e.pointerType === 'touch' && swipe.up(e.pointerId)) swiped = true; }, true);
addEventListener('click', e => { if (swiped && e.detail) { swiped = false; e.stopImmediatePropagation(); e.preventDefault(); } }, true);
const live = liveOf();
const padding = controller({
  act: name => { hand.pad(); if (name === 'home') homeSeen = true; if (name === 'a') S.play('select', document.activeElement); act(name); },
  // Held: View searches, + opens the menu where Home is out of reach, Home goes to Settings.
  hold: name => { hand.pad(); if (name === 'view') act('ls'); else if (name === 'menu') act('home'); else if (name === 'x') removing.undo(); else { homeSeen = true; if (isPage() && !top().settings) openSettings(); } },
  holdsX: () => removing.shown(),
  live: s => live.feed(s),
  found: p => { pad = p; if (p?.pressed) hand.pad(); else if (!p && hand.now === 'pad') hand.keys(); S.warm(); if (p) ask('pad', { kind: p.brand }).catch(() => {}); hints(); padChanged(); top()?.padChanged?.(); },
  scroll: dy => { const e = top()?.el.querySelector('.list,.detail,.scroll,.found'); if (e) e.scrollTop += dy; },
});
let full = false;
const setFullscreen = on => { full = on; invoke('set_fullscreen', { on }).catch(() => {}); for (const l of layers) l.fullChanged?.(); };
const leaving = () => layers.some(l => l.pending?.()) ? t('Changes you did not save are lost.') : t('Your library and your settings are kept.');
/* Quit and Restart are asked first, "Cancel" chosen. The host refuses both while a game runs or gets ready.
   On the card, not the help line: Settings is drawn again on return, which empties that line.
   A removal that waits happens before; refused, Oort stays to say so. */
const quit = async () => { if (await removing.finish()) invoke('quit').catch(e => { deny(); card(because(e)); }); };
const askQuit = () => held() || confirm(t('Quit Oort NX?'), leaving(), t('Quit'), quit, '');
const askRestart = () => held() || confirm(t('Restart Oort NX?'), leaving(), t('Restart app'), async () => { if (await removing.finish()) invoke('restart').catch(e => deny(null, because(e))); }, '');
const openLogs = () => invoke('open_logs').catch(e => deny(document.activeElement, because(e)));

/* ---------- The library ---------- */
let L = { games: [], total: 0, folders: 0 }, tab = 'All games', selected = null, home = 'spotlight', TABS = ['All games'], steamOnly = false, gamesShown = 'All games', listed = '';
/* Every game, whatever Steam or Sort and filter kept: what was just added or looked for is in it. */
const showAll = () => { steamOnly = false; gamesShown = 'All games'; tab = TABS[0]; };
const shownNow = () => tab + steamOnly + gamesShown;
/* `follow`: a game that must stay in sight, by default the one that runs if this very tab showed it. A game counts as played
   as soon as it starts, so it leaves Not played yet: every game is shown then. `shown` is the tab and the filter the answer is about: a page
   that closes reads the library too, and may have changed them before this answer comes. */
const reload = async (rescan = false, follow = playing && listed === shownNow() && game(playing.id)) => {
  let shown; const list = async method => { shown = shownNow(); L = await ask(method, { tab, sort: V.sort, played: gamesShown, source: steamOnly ? 'steam' : undefined }); };
  await list(rescan ? 'library.rescan' : 'library');
  if (follow && !game(follow.id) && shown !== TABS[0] + false + 'All games') { showAll(); await list('library'); }
  listed = shown;
  if (L.online) { const ids = L.games.filter(g => g.look).map(g => g.id); if (ids.length) invoke('online_look', { ids, front: false }).catch(() => {}); }
  // A large library's icons are read in parts, while the rest is there to play.
  clearTimeout(reload.more);
  if (L.more) reload.more = setTimeout(async () => { if (playing) return; await reload(true); refaces(); }, 400);
};
/* New pictures go in where they are: the place, the focus and the rest of the page do not move. */
const refaces = id => {
  for (const tile of homeLayer.el.querySelectorAll('.tile[data-id]')) { const g = game(tile.dataset.id); if (g && (!id || g.id === id)) $('.face', tile)?.replaceWith(face(g, tile.closest('.grid') ? 'cover' : 'icon')); }
  homeLayer.refreshed(id);
};
const game = id => L.games.find(g => g.id === id);
/* The game that runs, and what Steam does before it comes. */
const running = g => !!playing && playing.id === g?.id;
const steamSays = { waiting: () => t('Waiting for Steam to start the game…'), updating: () => t('Steam is updating this game. It starts after.') };
const awaited = g => running(g) && steamSays[playing.phase]?.();
const cancelGame = () => invoke('close_game').catch(() => {});
const resume = () => { S.play('play', document.activeElement); return invoke('resume_game').catch(() => S.play('deny')); };
/* The question is about this game only: `letGo` takes it away with it. */
const askClose = () => { const g = playing; if (g) confirm(t('Close %@?', g.name), t('Anything not saved in the game is lost.'), t('Close Game'), () => playing === g && cancelGame()).of = g; };
/* What would lose the game that runs, or its time, waits. */
const held = () => !!playing && (deny(document.activeElement, t('Close %@ first.', playing.name)), true);
/* What A does on a game: what makes it playable, never a page that only says it is not. */
const primary = g => awaited(g) ? [t('Cancel'), cancelGame] : running(g) ? abilities.includes('resume') ? [t('Resume'), resume, 'play'] : [t('Close Game'), askClose]
  : g.state === 'ready' ? [t('Play'), () => play(g.id), 'play'] : g.state === 'prepare' ? [t('Get ready'), () => openDetail(g.id, 'prepare')] : g.state === 'inputs' ? [t('Choose files'), () => openDetail(g.id, 'inputs')]
  : g.state === 'missing' ? [t('Choose the program'), () => relink(g)] : g.state === 'broken' ? [t('Open folder'), () => openFolder(g.id)] : [t('Details'), () => openDetail(g.id, 'inputs')];
/* The second key: Close Game beside Resume, else Options. */
const second = g => running(g) && !awaited(g) && abilities.includes('resume') ? key(t('Close Game'), askClose, { id: 'close' }) : key(t('Options'), () => openOptions(g.id), { id: 'options' });
const openFolder = (id, name = null) => invoke('open_folder', { id, name }).catch(e => deny(document.activeElement, because(e)));
const picture = (g, kind) => h('img', { src: artURL(g, kind), alt: '', draggable: 'false' });
/* A program's icon is small and square: it sits on Oort's halftone, at its own size, never stretched to fill. */
const plate = (g, kind, named) => h('span', { cls: 'plate' + (named ? ' named' : '') }, picture(g, kind), named && h('b', {}, g.name));
const faced = (g, kind) => g[kind] ? picture(g, kind) : kind === 'cover' ? g.mark || g.icon ? plate(g, g.mark ? 'mark' : 'icon', true) : h('b', {}, g.name) : g.mark ? plate(g, 'mark') : g.cover ? picture(g, 'cover') : h('b', {}, g.name);
const face = (g, kind) => h('span', { cls: 'face' + (removing.is(g.id) ? ' leaving' : '') }, faced(g, kind), awaited(g) ? h('span', { cls: 'todo' }, icon('sync')) : running(g) ? h('span', { cls: 'todo live' }, icon('play')) : g.state !== 'ready' && h('span', { cls: 'todo' }, icon(g.state === 'prepare' ? 'build' : g.state === 'inputs' || g.state === 'missing' ? 'folder' : 'info')));
const named = g => running(g) ? `${g.name}, ${awaited(g) || t('Game running')}` : g.name;
const heading = g => g.logo ? h('h1', {}, h('img', { cls: 'logo', src: artURL(g, 'logo'), alt: g.name })) : h('h1', { cls: 'hero' }, g.name);
const kindText = g => ({ program: t('Program'), steam: t('Steam') })[g.kind] || t('Recompilation');
/* Never played is one number, not a dash and a "Never". A first game of a few seconds counts: `last` says it, not the time. */
const stats = g => h('dl', { cls: 'stats' }, [[t('Playtime'), g.last ? duration(g.seconds) : t('Game page: Not played yet')], g.last && [t('Last played'), day(g.last)], g.year && [t('Release date'), g.year], [t('Kind'), kindText(g)]].filter(Boolean).map(([a, b]) => h('div', {}, h('dt', {}, a), h('dd', { cls: 'num' }, b))));
const genres = g => g.genres?.length > 0 && h('div', { cls: 'chips' }, g.genres.map(x => h('span', { cls: 'chip' }, x)));
const stateText = g => ({ inputs: () => t('Choose the files this game needs first.'), prepare: () => t('Get this game ready first.'), unsupported: () => because('unsupported-' + (g.reason || g.unsupported?.[0] || 'placing')),
  missing: () => t('The program is no longer where it was. Choose it again: the game keeps its play time and favorite.'), broken: () => because(g.reason || 'manifest-json') })[g.state]?.();
/* What the file picker takes for a program: on Linux, what may run. */
const programKinds = () => system === 'windows' ? ['exe', 'bat', 'cmd', 'lnk', 'url'] : [];
/* The program found elsewhere: the same game, chosen again through the app's own picker. */
const relink = g => pickFile({ title: () => t('Choose the program'), programs: true, extensions: programKinds(), done: async program => {
  try {
    const r = await ask('programs.relink', { key: g.key ?? g.program?.key, program }); S.play('success');
    // A link of Steam's: its game is in the library already.
    if (r.added) { showAll(); selected = r.added; }
    await reload(); if (r.added) while (layers.length > 1) pop();
    homeLayer.redraw(); top().refresh?.();
  } catch (e) { deny(document.activeElement, because(e)); }
} });
const favorite = async g => { const n = await ask('game.favorite', { id: g.id, on: !g.favorite }); S.play('confirm', document.activeElement); Object.assign(g, n); };
const remember = p => ask('settings.remember', p).catch(() => {});

const topBar = () => {
  const bar = h('div', { cls: 'tabs panel', role: 'tablist', 'aria-label': t('Library') }, h('span', { cls: 'pill' }), TABS.map(x => h('button', { role: 'tab', tabindex: '-1', 'aria-selected': x === tab, onclick: () => setTab(x) }, t(steamOnly && x === TABS[0] ? 'Steam' : x))));
  requestAnimationFrame(() => pill(bar));
  return h('div', { cls: 'top' }, padLabel(), h('div', { cls: 'mid' }, h('span', { cls: 'badge', 'data-badge': 'lb', 'aria-hidden': 'true' }), bar, h('span', { cls: 'badge', 'data-badge': 'rb', 'aria-hidden': 'true' }),
    // Beside the tabs, which stay in the middle; it says why games are missing.
    L.total > 0 && h('button', { cls: 'sift panel', tabindex: '-1', 'aria-label': t('Sort and filter'), 'aria-description': t(gamesShown), onclick: () => openSort() }, icon('tune'), gamesShown !== 'All games' && h('span', {}, t(gamesShown)))), V.clock && h('time', { cls: 'clock num' }, clockText()));
};
const pill = bar => { const on = $('[aria-selected=true]', bar), p = $('.pill', bar); if (on && p) { p.style.width = on.offsetWidth + 'px'; p.style.transform = `translateX(${on.offsetLeft}px)`; bar.scrollLeft = on.offsetLeft - (bar.clientWidth - on.offsetWidth) / 2; } };
const clockText = () => new Intl.DateTimeFormat(language, { hour: '2-digit', minute: '2-digit' }).format(new Date());
setInterval(() => document.querySelectorAll('.clock').forEach(c => { c.textContent = clockText(); }), 5000);
addEventListener('resize', () => document.querySelectorAll('.tabs').forEach(pill));
document.fonts.ready.then(() => document.querySelectorAll('.tabs').forEach(pill));

const setTab = async x => { steamOnly = false; tab = x; await reload(); homeLayer.redraw(); };
const shiftTab = d => { const i = Math.max(0, Math.min(TABS.length - 1, TABS.indexOf(tab) + d)); if (TABS[i] !== tab) { S.play('confirm'); const bar = $('.tabs', homeLayer.el); tab = TABS[i]; [...bar.querySelectorAll('[role=tab]')].forEach((b, k) => b.setAttribute('aria-selected', k === i)); pill(bar); setTimeout(() => setTab(tab), root.hasAttribute('data-still') ? 0 : 160); } else S.play('deny'); };

/* Steam's row in Add game, as the core decides it when the sheet opens (integrations, at add). */
let addable = [], gameSources = [];
const added = async r => {
  // Refused (changed since the sheet opened): the sheet shows the core's row as it is now.
  if (!r) { addable = (await ask('integrations', { at: 'add' }).catch(() => ({ entries: [] }))).entries; return top().refresh?.(); }
  showAll(); await reload(true); selected = L.games.find(g => g.kind === 'steam')?.id ?? selected; S.play('success'); while (layers.length > 1) pop(); homeLayer.redraw(); };
const addRows = () => [
  ...addable.map(e => entryRow(e, added, { at: 'add' })),
  ...gameSources.map(e => entryRow(e, null, { after: () => { while (layers.length > 1) pop(); selected = L.games[0]?.id ?? null; homeLayer.redraw(); } })),
].filter(Boolean);

/* A game folder that is not there (a drive unplugged) is a card of its own, first: its games are not lost, only out of reach. */
const lookAgain = async () => { await reload(true); S.play(L.missing?.length ? 'deny' : 'success'); homeLayer.redraw(); };
const missingCard = () => L.missing?.length ? [{ id: 'missing', ic: 'folder', name: () => t('Game folder not found'), say: () => t('Connect the drive that holds %@, then look again.', L.missing.join(', ')), verb: () => t('Look again'), run: lookAgain }] : [];
const cards = [{ id: 'add', ic: 'add', name: () => t('Add game'), run: () => openAdd() }];
const againCard = () => row(t('Look again'), icon('sync'), lookAgain, { id: 'again', ic: 'folder' });
const addCard = () => row(t('Add game'), icon('chevron'), () => openAdd(), { id: 'add', ic: 'add' });

/* The shelf: one row of tiles, one ring, one camera (SpotlightRowGeometry). */
const HOST = 174, PITCH = 178, START = 72, GROW = 1.3, ANCHOR = 2;
const shelf = () => {
  const lead = [...missingCard(), ...cards], items = [...lead, ...L.games], nodes = new Map(), el = h('div', { cls: 'shelf', role: 'listbox', 'aria-label': t('Library') }), ring = h('span', { cls: 'ring' }), name = h('span', { cls: 'name' });
  let at = Math.max(0, items.findIndex(x => x.id === selected)); if (selected == null || !items[at] || items[at].id !== selected) at = Math.min(lead.length, items.length - 1);
  el.append(ring, name);
  const u = n => `calc(${n.toFixed(1)}*var(--u))`;
  const place = i => START + i * PITCH + (i > at ? HOST * (GROW - 1) : 0) + 1 - Math.max(0, at - ANCHOR) * PITCH;
  const tile = i => { const x = items[i], b = h('button', { cls: 'tile', role: 'option', 'data-id': x.id, 'data-i': i, 'aria-label': x.run ? x.name() : named(x), onclick: e => { if (e.detail && x.id !== chosen) return set(+b.dataset.i, true); x.run ? x.run() : primary(x)[1](); } }, x.run ? h('span', { cls: 'face' }, icon(x.ic)) : face(x, 'icon')); return b; };
  const paint = () => {
    // Only the tiles near the screen exist, however long the library.
    const from = Math.max(0, at - 14), to = Math.min(items.length, at + 24);
    for (const [i, n] of nodes) if (i < from || i >= to) { n.remove(); nodes.delete(i); }
    for (let i = from; i < to; i++) {
      let n = nodes.get(i); if (!n) { n = tile(i); nodes.set(i, n); el.append(n); }
      n.style.transform = `translate(${u(place(i))},0) scale(${i === at ? GROW : 1})`; n.tabIndex = i === at ? 0 : -1; n.setAttribute('aria-selected', i === at); n.style.zIndex = i === at ? 2 : 1;
    }
    ring.style.transform = `translate(${u(place(at))},0) scale(${GROW})`; name.style.transform = `translate(${u(place(at) + HOST * GROW + 16)},0)`;
    const x = items[at]; name.textContent = x.run ? x.name() : x.name;
  };
  const set = (i, sound) => { at = i; selected = items[at].id; paint(); const n = nodes.get(at); n.focus({ preventScroll: true }); if (sound) S.move(n); changed(); };
  const refreshed = () => { for (const [k, x] of items.entries()) if (!x.run) items[k] = game(x.id) || x; };
  const changed = () => { homeLayer.info(); settle(); if (items[at] && !items[at].run) { clearTimeout(shelf.t); shelf.t = setTimeout(() => remember({ game: selected }), 1500); } };
  selected = items[at]?.id ?? null; paint();
  return { el, refreshed, get item() { return items[at]; }, focus: () => nodes.get(at)?.focus({ preventScroll: true }), has: e => e.closest('.shelf') === el, step: d => { const i = at + d; if (i < 0 || i >= items.length) S.play('deny', nodes.get(at)); else set(i, true); }, end: d => set(d < 0 ? 0 : items.length - 1, true), set: i => set(i, false), index: e => +e.dataset.i, find: id => items.findIndex(x => x.id === id) };
};

const homeLayer = (() => {
  const el = h('section'), layer = { el };
  let row = null, grid = null, box = null, ringGrid = null;
  const current = () => home === 'spotlight' ? row?.item : game(selected);
  const spotlight = () => { row = shelf(); grid = null; box = h('div', { cls: 'info' }); return [topBar(), row.el, box]; };
  const collection = () => {
    row = null; ringGrid = h('span', { cls: 'ring' }); if (!game(selected)) selected = L.games[0]?.id ?? null;
    box = h('div', { cls: 'gridinfo' });
    grid = h('div', { cls: 'grid', role: 'listbox', 'aria-label': t('Collection') }, ringGrid, L.games.map(g => h('button', { cls: 'tile', role: 'option', 'data-id': g.id, 'aria-label': named(g), onclick: e => { if (e.detail && g.id !== chosen) return e.currentTarget.focus({ preventScroll: true }); primary(g)[1](); } }, face(g, 'cover'))));
    return [topBar(), h('div', { cls: 'gridpage' }, box, h('div', { cls: 'scroll' }, grid))];
  };
  // A tab or a filter that keeps no game says so, in both views.
  const nothing = () => t('No games in %@', t(gamesShown === 'All games' ? tab : gamesShown));
  const empty = () => [topBar(), h('div', { cls: 'empty' }, L.total ? [h('h1', {}, nothing())]
    : L.missing?.length ? [h('h1', {}, t('Game folder not found')), h('p', { cls: 'say' }, missingCard()[0].say()), h('div', { cls: 'rows' }, againCard(), addCard())]
    : [h('h1', {}, t('Add your first game')), h('p', { cls: 'say' }, t('Oort NX shows the games you already have. Nothing is moved or changed.')), h('div', { cls: 'rows' }, addCard())])];
  const draw = () => !L.games.length && (home === 'collection' || !L.total) ? (row = grid = null, empty()) : home === 'spotlight' ? spotlight() : collection();
  layer.refreshed = id => { row?.refreshed(); const x = current(); if (layer === top() && x && !x.run && (!id || x.id === id)) { const keep = document.activeElement?.dataset?.id, inside = box?.contains(document.activeElement); layer.info(true); if (inside) box.querySelector(`[data-id="${keep}"]`)?.focus({ preventScroll: true }); settle(); } };
  layer.info = quiet => {
    if (!box) return;
    box.classList.toggle('quiet', !!quiet);
    const x = current();
    clearTimeout(layer.look); if (L.online && x?.look) layer.look = setTimeout(() => invoke('online_look', { ids: [x.id], front: true }).catch(() => {}), 700);
    if (!x) return box.replaceChildren();
    if (x.id === 'add' && !L.games.length) return fill(box, h('h1', { cls: 'hero' }, nothing()));
    if (x.run) return fill(box, h('h1', { cls: 'hero' }, x.name()), h('p', { cls: 'say' }, x.say ? x.say() : t('Games from Steam, any program, or a folder of recompiled games.')));
    if (home === 'collection') return fill(box, h('h1', { cls: 'hero' }, x.name), awaited(x) && h('p', { cls: 'say', role: 'status' }, awaited(x)), stats(x));
    const [label, run, ic] = primary(x);
    fill(box, heading(x), h('div', { cls: 'keys' }, key(label, run, { ic, id: 'primary', off: unplayable(x) }), second(x), key('', async () => {
      await favorite(x);
      if (current()?.id !== x.id) return;
      const active = document.activeElement, keep = box.contains(active) && active.dataset.id;
      layer.info();
      if (keep && layer === top()) $(`[data-id="${keep}"]`, box)?.focus();
    }, { ic: x.favorite ? 'favorite' : 'favoriteBorder', cls: 'round', id: 'heart', aria: x.favorite ? t('Remove from favorites') : t('Add to favorites') })), awaited(x) ? h('p', { cls: 'say', role: 'status' }, awaited(x)) : x.state !== 'ready' && h('p', { cls: 'say' }, stateText(x)), stats(x), genres(x));
  };
  layer.redraw = () => { el.replaceChildren(...draw()); layer.info(); if (layer === top()) { layer.focus(); settle(); } };
  // A game started, went on or ended: the same game, the same key, the same place in the grid.
  layer.played = () => {
    const a = document.activeElement, on = layer === top() && box?.contains(a) && a.dataset.id, at = $('.scroll', el)?.scrollTop;
    layer.redraw(); box?.classList.add('quiet');
    if (at) $('.scroll', el).scrollTop = at;
    if (on) { layer.keep = on; restore(layer); }
  };
  layer.focus = () => { if (row) row.focus(); else if (grid) { const b = grid.querySelector(`[data-id="${selected}"]`); b && (b.focus({ preventScroll: true }), b.scrollIntoView({ block: 'nearest' })); } else first(layer); };
  layer.back = () => { if (!row && !grid) return restore(layer); if (layer.keep && ['primary', 'options', 'close', 'heart'].includes(layer.keep)) restore(layer); else layer.focus(); };
  layer.art = () => { const x = current(); return x && !x.run && x.hero ? artURL(x, 'hero') : null; };
  layer.onfocus = e => {
    if (row && row.has(e)) { const i = row.index(e); if (row.item?.id !== e.dataset.id) row.set(i); }
    if (grid && e.closest('.grid')) { ringGrid.style.cssText = `width:${e.offsetWidth * 1.04}px;height:${e.offsetHeight * 1.04}px;transform:translate(${e.offsetLeft - e.offsetWidth * .02}px,${e.offsetTop - e.offsetHeight * .02}px)`; if (selected !== e.dataset.id) { selected = e.dataset.id; layer.info(); settle(); remember({ game: selected }); } }
  };
  layer.move = (dir, a) => {
    if (!row || !row.has(a)) { if (row && dir === 'up') { row.focus(); S.move(a); return true; } return false; }
    if (dir === 'left' || dir === 'right') { row.step(dir === 'left' ? -1 : 1); return true; }
    if (dir === 'down') { const k = $('.key', box); if (k) go(k); else S.play('deny', a); return true; }
    return true;
  };
  const other = () => { home = home === 'spotlight' ? 'collection' : 'spotlight'; S.play('open'); remember({ home }); if (!game(selected) && home === 'collection') selected = L.games[0]?.id ?? null; layer.redraw(); };
  layer.actions = {
    b: () => { if (steamOnly) { S.play('back'); return setTab(TABS[0]); } if (row && !row.has(document.activeElement)) { S.play('back'); row.focus(); } },
    x: () => { const x = current(); if (x && !x.run) openDetail(x.id); }, y: () => openSearch(), ls: () => openSearch(), menu: () => { const x = current(); x && !x.run ? openOptions(x.id) : S.play('deny', document.activeElement); }, view: () => V.viewSwitches && other(), rs: () => openSort(),
    lb: () => shiftTab(-1), rb: () => shiftTab(1), lt: () => row ? row.end(-1) : edge(-1), rt: () => row ? row.end(1) : edge(1),
  };
  const edge = d => { const list = grid ? focusable(grid) : []; const e = list[d < 0 ? 0 : list.length - 1]; if (e) go(e); };
  // Where this layer's shelf takes a wheel or a finger.
  layer.slide = d => { if (!row) return false; if (d) row.step(d); return true; };
  layer.pitch = () => Math.max(40, $('.shelf .ring', el)?.offsetWidth || 0);
  layer.play = () => { const x = current(); if (x) x.run ? x.run() : primary(x)[1](); };
  layer.context = e => { const id = e.closest('.tile')?.dataset.id ?? (e.closest('.key') || e === document.body ? current()?.id : null), g = id && game(id); if (!g) return; if (row) { const i = row.find(id); if (i >= 0) row.set(i); } else if (grid) grid.querySelector(`[data-id="${CSS.escape(id)}"]`)?.focus({ preventScroll: true }); openOptions(id); };
  layer.hints = () => {
    const x = current(), g = x && !x.run ? x : null, onTile = !document.activeElement?.classList.contains('key');
    return [[steamOnly && ['b', t('All games'), layer.actions.b], V.viewSwitches && L.total && ['view', home === 'spotlight' ? t('Collection') : t('Spotlight'), other, inPad() && t('Hold: %@', t('Search'))], L.total && ['y', t('Search'), openSearch], menuHint()],
      [g && onTile && ['x', t('Details'), () => openDetail(g.id)], g && ['menu', t('Options'), () => openOptions(g.id)], x && !(g && unplayable(g)) && ['a', g ? onTile ? primary(g)[0] : t('Select') : x.verb?.() || t('Open')], L.total && ['rs', t('Sort and filter'), openSort, t({ recent: 'Sort: Recent', name: 'Sort: Name', added: 'Sort: Recently added', playtime: 'Sort: Playtime' }[V.sort])]]];
  };
  return layer;
})();

/* ---------- A program removed: it waits, with a way back, on the library and on a game's page ---------- */
const removing = removal({
  el: $('#leaving'), status: $('#leaving-status'), t, ask, key, pointing: () => hand.now === 'mouse',
  covered: () => { const l = top(); return !l || !isPage(l) || !!l.page; },
  ways: () => inPad() ? [t('Undo: Activity center'), badgeText('x'), t('Hold: %@', t('Undo'))] : hand.now === 'touch' ? [t('Undo: Activity center')] : [t('Undo: Ctrl+Z or the activity center'), 'Tab', t('Choose')],
  gave: () => restore(top()),
  marked: g => {
    for (const e of document.querySelectorAll(`.tile[data-id="${g.id}"] .face`)) e.classList.toggle('leaving', removing.is(g.id));
    if (top() === homeLayer) homeLayer.refreshed(g.id); else homeLayer.info(true);
    // Its page, and its options when they are open: Play is there too.
    for (const l of [...layers]) if (l.id === g.id || l.options === g.id) l.refresh();
  },
  gone: async (g, done) => {
    const at = L.games.findIndex(x => x.id === g.id), key = document.activeElement?.dataset?.id, was = selected;
    await reload();
    // The game beside it takes its place.
    if (done && selected === g.id) selected = L.games[Math.min(at, L.games.length - 1)]?.id ?? null;
    while (done && layers.some(l => l.id === g.id)) pop();
    homeLayer.redraw();
    if (top() === homeLayer && selected === was && ['primary', 'options', 'close', 'heart'].includes(key)) $(`[data-id=${key}]`, homeLayer.el)?.focus({ preventScroll: true });
  },
  failed: (g, e) => { S.play('deny'); card(t('%@ is still in your library. %@', g.name, because(e))); },
});
/* The notice is no layer: the screen remembers where the player was, as when one opens over it. */
const toNotice = () => { const layer = top(), e = document.activeElement, inside = layer.el.contains(e); layer.keep = inside && e.dataset.id || null; layer.kept = inside ? e : null; removing.focus(); };
/* Leaving, a program cannot be started; it can still be chosen again, when it moved. */
const unplayable = g => g.state === 'ready' && removing.is(g.id);

/* ---------- A game's page ---------- */
/* A game read again by what shows it. Removed, it is gone before its layers are: they close on what was last read. */
const readGame = d => ask('game', { id: d.id }).catch(e => { if (e !== 'game-missing') throw e; return d; });
const openDetail = async (id, section) => {
  let d = await ask('game', { id });
  const layer = { el: h('section'), art: () => d.hero ? artURL(d, 'hero') : null };
  const refresh = async next => { d = next || await readGame(d); again(layer, draw); };
  const change = p => p.then(refresh).catch(e => deny(document.activeElement, because(e)));
  // The file the game still waits for: one to choose, else one to copy into its folder.
  const waiting = () => d.inputs?.find(i => !i.path && !i.optional && !i.place) || d.inputs?.find(i => i.place && !i.place.found && !i.optional);
  // A file the project's own launcher would copy: the player copies it, and the row opens the folder it goes in.
  const placed = i => row(i.label || i.id, [i.place.found ? t('In the game’s folder') : i.optional ? t('Optional') : t('Missing'), dot(i.place.found ? 'ok' : i.optional ? 'mark' : '')], () => openFolder(id, 'input:' + i.id),
    { id: 'input-' + i.id, ic: i.role === 'key' ? 'key' : 'folder', sub: i.place.found ? i.place.folder : i.place.names.length ? t('Copy %@ into %@', i.place.names.join(', '), i.place.folder) : t('Copy its files into %@', i.place.folder) });
  // Oort changes nothing in a game's mods: it opens the folder the game declares, or says there is none. Not told (a manifest
  // that cannot be read, a folder it does not know), it says nothing.
  const mods = () => d.mods === undefined ? null : d.mods ? row(t('Open mods folder'), d.mods.found ? icon('chevron') : t('This folder does not exist yet.'), () => openFolder(id, 'mods'), { id: 'mods', ic: 'puzzle', sub: d.mods.folder, off: !d.mods.found && t('This folder does not exist yet.') })
    : row(t('Mods'), t('This source does not support mods'), () => {}, { id: 'mods', ic: 'puzzle', off: t('This source does not support mods') });
  const toFile = () => { const i = waiting(), r = i && $(`[data-id="input-${CSS.escape(i.id)}"]`, layer.el) || $('[data-id^="input-"]', layer.el); if (r) go(r); };
  const draw = () => {
    const [label, run, ic] = primary(d), busy = preparing?.id === id, place = waiting()?.place && waiting();
    // Each state's main key does what makes the game playable.
    const main = running(d) || d.state === 'ready' ? key(label, run, { ic, id: 'primary', off: unplayable(d) })
      : d.state === 'prepare' ? key(busy ? t('Getting ready…') : t('Get ready'), () => prepare(id), { ic: 'build', id: 'primary', off: busy && because('already-preparing') })
      : d.state === 'inputs' || d.state === 'unsupported' && !place ? key(t('Choose files'), toFile, { ic: 'folder', id: 'primary' })
      : d.state === 'unsupported' ? key(t('Open folder'), () => openFolder(id, 'input:' + place.id), { ic: 'folder', id: 'primary' })
      : d.state === 'missing' ? key(t('Choose the program'), () => relink(d), { ic: 'folder', id: 'primary' })
      : key(t('Open folder'), () => openFolder(id), { ic: 'folder', id: 'primary' });
    // The top of the Mac's page, piece by piece (DetailsTopBlock.swift); below it, what only this page shows.
    const body = h('div', { cls: 'in' }, h('div', { cls: 'intro' }, heading(d), d.project && d.project !== d.name && h('p', { cls: 'say maker' }, d.project),
      h('div', { cls: 'keys' }, main, d.state === 'unsupported' && d.repo && key(t('Open the project'), () => link('https://github.com/' + d.repo), { ic: 'link', id: 'project' }),
        second(d), key('', async () => { await favorite(d); refresh(); }, { ic: d.favorite ? 'favorite' : 'favoriteBorder', cls: 'round', id: 'heart', aria: d.favorite ? t('Remove from favorites') : t('Add to favorites') }),
        key('', () => openFolder(id), { ic: 'folder', cls: 'round', id: 'folder', aria: t('Open folder') })),
      busy && h('div', { cls: 'wait' }, h('div', { cls: 'bar', role: 'progressbar', 'aria-label': t('Getting ready…'),
        'aria-valuemin': 0, 'aria-valuemax': 1, 'aria-valuenow': preparing.value, style: `--at:${preparing.value}` }, h('i')),
      h('p', { cls: 'say', role: 'status' }, preparing.text || d.prepare?.label || ''), key(t('Cancel'), () => invoke('close_game'), { id: 'stop' })),
      awaited(d) && h('p', { cls: 'say state', role: 'status' }, awaited(d)), d.state !== 'ready' && !busy && h('p', { cls: 'say state' }, stateText(d)), stats(d), genres(d),
      d.about ? h('div', { cls: 'about', tabindex: '0', 'data-id': 'about' }, d.about.split(/\n+/).map(x => h('p', {}, x)), d.source && h('small', {}, t('Source: %@', d.source))) : h('p', { cls: 'about say' }, t('No description for this game yet.'))),
      [h('h2', {}, t('Details')), h('dl', { cls: 'facts' }, [[t('Publisher'), d.publisher], [t('Developer'), d.developer], [t('Release date'), d.year], [t('Version'), d.version], [t('Installed in'), d.folder], [t('Saves'), t('In the game')]].filter(x => x[1]).map(([a, b]) => h('div', {}, h('dt', {}, a), h('dd', {}, b)))), h('div', { cls: 'rows' }, mods(), d.page && row(t('Open the page this comes from'), icon('link'), () => link(d.page), { id: 'page', sub: d.page.replace(/^https:\/\//, '').split('/')[0] }), row(t('Details and artwork'), icon('chevron'), () => openOptions(id, 'look'), { id: 'look', ic: 'image', sub: wording(d.information.pictures) }))],
      d.inputs?.length && [h('h2', { 'data-part': 'inputs' }, t('Files')), h('div', { cls: 'rows' }, d.inputs.map(i => i.place ? placed(i)
        : row(i.label || i.id, [i.path ? h('span', {}, i.path.split(/[\\/]/).pop()) : i.optional ? t('Optional') : t('Missing'), dot(i.path ? 'ok' : i.optional ? 'mark' : '')], () => pickFile({ title: () => i.label || t('Files'), extensions: i.extensions, folders: i.folder, files: i.file, done: path => change(ask('game.input', { id, input: i.id, path })) }), { id: 'input-' + i.id, ic: i.role === 'key' ? 'key' : 'folder', sub: i.path && i.unchecked ? t('Oort NX does not check this copy; the project does.') : i.shared ? t('Kept where it is. Only its path is remembered.') : null })))],
      d.prepare && [h('h2', { 'data-part': 'prepare' }, t('Get ready')), h('div', { cls: 'rows' }, d.prepare.options.map(o => row(o.label, h('span', { cls: 'sw' }), () => change(ask('game.option', { id, option: o.id, on: !o.on })), { id: 'option-' + o.id, role: 'switch', checked: o.on, sub: [o.note, o.license && t('Turning this on accepts: %@', o.license.name), o.required && t('Required')].filter(Boolean).join(' ') })), d.prepare.options.filter(o => o.license?.url).map(o => row(t('Read: %@', o.license.name), icon('link'), () => link(o.license.url), { id: 'license-' + o.id })), row(d.prepare.needed ? t('Get ready') : t('Get ready again'), d.prepare.needed ? t('Needed') : t('Done'), () => prepare(id), { id: 'prepare', ic: 'build', sub: d.prepare.label, off: busy ? because('already-preparing') : d.state === 'inputs' || d.state === 'unsupported' ? stateText(d) : null }))],
      d.repo && [h('h2', {}, t('Project')), h('div', { cls: 'rows' }, row(d.repo, icon('link'), () => link('https://github.com/' + d.repo), { id: 'repo' }))]);
    return [h('div', { cls: 'detail' }, body)];
  };
  layer.el.append(...draw());
  layer.redraw = layer.played = () => refresh(); layer.refresh = refresh; layer.id = id;
  layer.hints = () => [[['b', t('Back'), () => act('b')], ['y', t('Search'), openSearch], menuHint()], [['menu', t('Options'), () => openOptions(id)], aHint()]];
  layer.actions = { menu: () => openOptions(id), y: () => openSearch(), ls: () => openSearch() };
  layer.context = () => openOptions(id); layer.play = () => $('[data-id=primary]', layer.el)?.click();
  layer.gone = async () => { await reload(); homeLayer.redraw(); };
  layer.back = () => refresh();
  S.play('open'); push(layer);
  if (section === 'inputs' && waiting()) toFile();
  else if (section) { const e = layer.el.querySelector(`[data-part=${section}]+.rows .row`); if (e) go(e); }
};
const link = url => invoke('open_link', { url }).catch(e => deny(document.activeElement, because(e)));

/* ---------- Options of one game: a short panel beside it, then all its settings on two levels ---------- */
/* What one game can do, each row once: the panel and the pages take theirs from here, with an icon in the panel only, as on the
   Mac. `leave` closes what is open over the game. */
const optionRows = (d, { set, refresh, leave, icons }) => {
  const id = d.id, changed = n => { refresh(n); reload().then(() => refaces(id)); };
  const choosePicture = kind => pickFile({ title: () => t('Choose an image'), extensions: ['png', 'jpg', 'jpeg', 'webp'], done: path => ask('game.picture', { id, kind, path }).then(changed).catch(e => deny(document.activeElement, because(e))) });
  const kinds = [['cover', t('Cover')], ['icon', t('Icon')], ['hero', t('Background')], ['logo', t('Logo')]], blocked = !running(d) && d.state !== 'ready' && stateText(d);
  return {
    play: row(running(d) ? primary(d)[0] : t('Play'), '', () => { leave(); primary(d)[1](); }, { id: 'play', ic: icons && (running(d) ? primary(d)[2] || 'close' : 'play'), sub: awaited(d), off: blocked || unplayable(d), help: blocked }),
    // A program has no files to choose: its own line chooses the program instead.
    files: d.program ? row(t('Choose the program'), d.state === 'missing' ? [t('Not found'), dot('bad')] : icon('chevron'), () => relink(d), { id: 'relink', ic: icons && 'terminal', sub: d.program.path, help: t('The same game, with its play time and favorite.') })
      : row(t('Files and setup'), icon('chevron'), () => openDetail(id, 'inputs'), { id: 'files', ic: icons && 'build' }),
    favorite: row(t('Favorite'), h('span', { cls: 'sw' }), async () => { await favorite(d); await reload(); homeLayer.redraw(); layers.find(l => l.id === id)?.refresh(); refresh(); }, { id: 'fav', ic: icons && 'star', role: 'switch', checked: !!d.favorite, help: t('On your Favorites tab.') }),
    all: row(t('All settings'), icon('chevron'), () => openGameSettings(id), { id: 'all', ic: 'settings', help: t('All settings for this game.') }),
    look: [...kinds.map(([kind, label]) => row(label, [d.pictures?.includes(kind) ? t('Yours') : d[kind] || kind === 'icon' && d.mark ? t('Automatic') : t('No picture'), icon('chevron')], () => d.pictures?.includes(kind) ? dialog(label, t('Your own picture is copied into Oort NX’s folder. The file you chose is not changed.'), [[t('Choose another'), () => choosePicture(kind)], [t('Put it away'), () => ask('game.picture', { id, kind }).then(changed)], [t('Cancel'), () => {}]]) : choosePicture(kind), { id: 'pic-' + kind, help: t('A PNG, JPEG or WebP of yours. It stays on this computer.') })),
      d.program && row(t('Name'), d.name, () => type(t('Name'), d.name, async name => { await ask('programs.rename', { key: d.program.key, name }); await reload(); await refresh(); }), { id: 'rename' }),
      entryRow({ ...d.information.online, icon: null }, null, { chevron: false, game: () => [id, d.name, changed], after: async () => { const n = await refresh(); if (n.information.online.open === 'match') openMatch(id, n.name, changed); } })],
    place: [row(t('Open folder'), icon('folder'), () => openFolder(id), { id: 'open', sub: d.folder }),
      ...(d.actions || []).map(a => row(word(a.label), icon('folder'), () => openFolder(id, a.open), { id: 'do-' + a.id, help: a.help }))],
    remove: d.program && row(t('Remove from the library'), '', () => running(d) ? held() : confirm(t('Remove %@?', d.name), t('The program and the game’s file stay where they are.'), t('Remove'), () => { while (layers.length > 1) pop(); return removing.start(d, d.program.key); }), { id: 'remove', cls: 'danger', off: removing.is(d.id), help: t('The program and the game’s file stay where they are.') }),
    setting: s => s.kind === 'elsewhere' ? row(word(s.label), t('In the game’s own menu'), null, { id: 's-' + s.id, off: true, help: s.help })
      : s.kind === 'slider' ? stepper(word(s.label), s.value, s, v => set(s, v), { id: 's-' + s.id, help: s.help, text: s.text, off: !s.enabled })
      : chooser(word(s.label), s.choices.map((c, i) => [i, word(c)]), s.value, v => set(s, v), { id: 's-' + s.id, help: s.help, text: s.text, off: !s.enabled }),
  };
};
/* The game as it is now, read again after each change, for the layer that shows it; nothing if the player went elsewhere meanwhile. */
const optionsOf = async (id, icons) => {
  const under = top();
  let d = await ask('game', { id });
  if (top() !== under) return null;
  const floor = layers.length - (under.aside ? 1 : 0);
  const refresh = async n => { d = n || await readGame(d); if (layers.includes(own.layer)) own.layer.draw(); return d; };
  const set = (s, value) => ask('game.setting', { id, setting: s.id, value }).then(refresh).catch(e => deny(document.activeElement, because(e)));
  const own = { refresh, get game() { return d; }, rows: () => optionRows(d, { set, refresh, icons, leave: () => { while (layers.length > floor) pop(); } }) };
  return own;
};
const openOptions = async (id, start) => {
  if (start === 'look') return openGameSettings(id, start);
  const own = await optionsOf(id, true);
  if (!own) return;
  own.layer = aside(() => own.game.name, () => { const r = own.rows(); return h('div', { cls: 'rows' }, r.play, r.files, r.favorite, r.all); }, { back: () => own.refresh() });
  own.layer.refresh = own.layer.redraw = own.layer.played = () => own.refresh();
  own.layer.options = id; own.layer.actions.menu = () => act('b');
};
/* All settings (GameSettingsScreen): the pages at the side, one card for the page shown. */
const openGameSettings = async (id, start) => {
  const own = await optionsOf(id, false);
  if (!own) return;
  let at = start || 'general';
  const pages = () => {
    const r = own.rows(), list = own.game.settings || [], groupOf = s => s.advanced ? t('Advanced') : s.group ? word(s.group) : t('Game settings'), names = [...new Set(list.map(groupOf))];
    return [{ id: 'general', title: t('General'), ic: 'settings', rows: [r.play, r.favorite] },
      ...names.map((name, i) => ({ id: 'set' + i, title: name, ic: 'tune', rows: list.filter(s => groupOf(s) === name).map(r.setting) })),
      { id: 'look', title: t('Details and artwork'), ic: 'image', rows: r.look },
      { id: 'place', title: t('Files'), ic: 'folder', rows: [r.files, ...r.place, r.remove] }];
  };
  const draw = () => { const list = pages(), now = list.find(x => x.id === at) || list[0]; at = now.id; return shellOf(own.game.name, list.map(x => ({ id: 'g-' + x.id, title: x.title, ic: x.ic, on: x === now, pick: () => { at = x.id; layer.draw(); } })), now.title, [h('div', { cls: 'rows' }, now.rows)]); };
  const layer = own.layer = { el: h('section'), page: true, options: id, draw: () => again(layer, draw) };
  layer.refresh = layer.redraw = layer.back = layer.played = () => own.refresh();
  shellActions(layer); layer.el.append(...draw());
  S.play('open'); push(layer);
};

/* ---------- Information online: asked first, and corrected by hand ---------- */
/* The question asked before information online is on, as the core says it (hello): what it does and sends, No and Yes.
   The first steps ask it too. */
let onlineQuestion = null;
const askOnline = after => confirm(wording(onlineQuestion.title), wording(onlineQuestion.text), wording(onlineQuestion.yes), async () => { await ask('online.set', { on: true }); S.play('success'); await reload(); await after?.(); }, '', wording(onlineQuestion.no));
const openMatch = (id, name, done) => {
  let text = name, list = null, said = () => t('Looking…'), turn = 0;
  const look = async () => {
    const me = ++turn; list = null; said = () => t('Looking…'); layer.refresh();
    try { const r = (await invoke('online_search', { id, text })).choices; if (me !== turn) return; list = r; said = r.length ? null : () => t('No game found with this name.'); } catch (e) { if (me !== turn) return; said = () => because(e); }
    if (layers.includes(layer)) layer.refresh();
  };
  const take = async run => { said = () => t('Looking…'); list = null; layer.refresh(); try { await run(); S.play('success'); const n = await ask('game', { id }); pop(); done(n); } catch (e) { said = () => because(e); layer.refresh(); } };
  const layer = sheet(() => t('Choose the right game'), () => [h('p', { cls: 'say', 'aria-live': 'polite' }, said?.() || t('Choose the game this is. Its cover and description replace the ones shown.')), h('div', { cls: 'rows' }, row(t('Name to look for'), text, () => type(t('Name to look for'), text, x => { if (x) { text = x; look(); } }), { id: 'text', ic: 'search' }), (list || []).map((c, i) => row(c.title, c.appID ? t('Steam store') : 'Wikipedia', () => take(() => invoke('online_pick', { id, choice: c })), { id: 'c' + i, ic: 'image' })), row(t('None of these'), '', () => take(() => ask('online.none', { id })), { id: 'none', ic: 'close', help: t('Nothing found online is shown for this game, and it is not looked for again.') }))]);
  look();
};
let redone = 0;
/* A game found while the player is elsewhere: its pictures change in place. */
const found = ({ id }) => { clearTimeout(redone); redone = setTimeout(async () => { if (playing) return; await reload(); refaces(); const l = layers.find(x => x.id === id && x.refresh); l?.refresh(); }, 900); };

/* ---------- Rows about integrations: each as the core decides it (integrations), sent back as it was shown ---------- */
/* The pages a row may open, each once. One the core names and this app does not have is refused. */
const PAGES = { programs: () => openProgram(), folder: o => pickFolder(o.after), match: (o, el) => o.game ? openMatch(...o.game()) : deny(el, ''), onlineQuestion: o => askOnline(o.after), integrations: () => openIntegrations() };
/* The core's words, [key, count?, args…]; "%@" alone is shown as it is (a path, a number). */
const wording = w => w && (w[0] === '%@' ? String(w[1]) : t(...w));
/* o.at: the place; o.chevron: false where a page opens without one; o.press: A, when the place keeps
   the choice itself (the first steps); o.game: the match page's arguments; o.after: what the caller does on return. */
const entryRow = (e, done, o = {}) => row(wording(e.title), [wording(e.value), e.checked != null && h('span', { cls: 'sw' }), e.open && o.chevron !== false && icon('chevron')].filter(Boolean),
  el => (o.press || askEntry)(e, el, done, o.at, o), { id: e.id, ic: e.icon, role: e.checked != null ? 'switch' : null, checked: e.checked, sub: wording(e.sub), help: e.help?.map(wording).join('. ') });
const askEntry = (e, el, done, at, o = {}) => {
  if (e.open) return PAGES[e.open] ? PAGES[e.open](o, el) : deny(el, '');
  if (!e.token) return;
  // The core does it if the row is still the one shown and was not done since; else the row is drawn again.
  const run = async () => { if (e.checked != null) S.play('confirm', document.activeElement); try { done(await ask('integrations.act', { at, id: e.id, token: e.token })); } catch (x) { deny(el, ['stale', 'entry-missing'].includes(x) ? '' : because(x)); done(null); } };
  return run();
};

/* ---------- Integrations: one shared description, desktop effects ---------- */
const screenWords = text => sayScreen(text, t, language);
const openScreenQuestion = (q, run) => {
  const choices = [...q.choices.filter(c => c.role !== 'cancel'), ...q.choices.filter(c => c.role === 'cancel')];
  dialog(screenWords(q.title), screenWords(q.message),
    choices.map(c => [screenWords(c.title), c.role === 'destructive' ? run : () => {}, c.role === 'destructive' ? 'danger' : '']), { focus: choices.indexOf(q.choices[q.focus]) });
};

const openIntegrations = async () => {
  const under = top();
  if (layers.some(l => l.integration)) return deny(document.activeElement);
  try {
    let data = await ask('integrations'), busy = false;
    if (top() !== under) return;
    const opened = new Map();
    function display(updated) {
      data = updated;
      for (const [id, layer] of opened) {
        const next = data.screens.find(s => s.id === id);
        if (!next) continue;
        layer.update(next, data.hints[id]);
        if (layer.el.hidden) layer.needsRedraw = true;
        else layer.redraw();
      }
    }
    async function mutate(screen, node) {
      const target = document.activeElement, token = data.tokens[screen.id]?.[node.id];
      if (!token || busy) return deny(target);
      busy = true;
      const host = opened.get(screen.id);
      host?.el.setAttribute('aria-busy', 'true');
      try {
        const updated = await ask('integrations.act', { screen: screen.id, id: node.id, token });
        if (node.on != null) S.play('confirm', target);
        display(updated);
        await reload(updated.rescan);
        homeLayer.redraw();
      } catch (e) {
        const stale = ['stale', 'entry-missing'].includes(e);
        if (!stale) deny(target, e === 'settings-draft' ? t('Save or discard your settings changes first.') : because(e));
        display(await ask('integrations').catch(() => data));
      } finally {
        busy = false;
        host?.el.removeAttribute('aria-busy');
      }
    }
    function perform({ intent, id }, { screen, node }) {
      if (intent === 'back') { S.play('back'); return pop(); }
      if (busy) return deny(document.activeElement);
      if (intent === 'open') return show(`${data.screens[0].id}.${id}`);
      if (intent === 'toggle' && id === 'steam' && node.on && held()) return;
      if (intent === 'toggle' || intent === 'owner' && id === 'clearOnline') return mutate(screen, node);
      // Programs already added are listed in Settings, Home; the first one is added from here.
      if (intent === 'owner' && id === 'programs') return ask('folders').then(f => f.programs.length ? openPrograms() : openProgram('', async () => display(await ask('integrations'))));
      if (intent === 'owner' && id === 'steamGames') {
        if (layers.some(l => l.settings && l.pending())) return deny(document.activeElement, t('Save or discard your settings changes first.'));
        showAll(); steamOnly = true;
        while (layers.length > 1) pop();
        return reload().then(() => { selected = L.games[0]?.id ?? null; homeLayer.redraw(); });
      }
      return deny(document.activeElement);
    }
    function show(id) {
      const screen = data.screens.find(s => s.id === id);
      if (!screen) return deny(document.activeElement);
      const picture = name => name === 'steam' ? h('i', { cls: 'screen-steam', 'aria-hidden': 'true' }) : null;
      const question = (q, run) => busy ? deny(document.activeElement) : openScreenQuestion(q, run);
      const layer = screenLayer({ screen, hints: data.hints[id], say: screenWords, perform, question, go, deny, picture });
      layer.integration = true;
      layer.redraw = () => {
        if (layer.el.hidden) { layer.needsRedraw = true; return; }
        layer.needsRedraw = false;
        again(layer, layer.draw);
      };
      layer.back = () => layer.needsRedraw ? layer.redraw() : restore(layer);
      layer.gone = () => opened.delete(id);
      opened.set(id, layer);
      S.play('open'); push(layer);
    }
    show(data.screens[0].id);
  } catch (e) {
    if (top() === under) deny(document.activeElement, because(e));
  }
};

/* ---------- Rows that hold a value ---------- */
const chooser = (label, options, value, set, o = {}) => {
  const i = options.findIndex(x => x[0] === value), at = i < 0 ? 0 : i;
  const step = d => { const n = i < 0 ? 0 : (at + d + options.length) % options.length; S.play('confirm', document.activeElement); set(options[n][0]); };
  const e = row(label, [o.mark && dot('mark'), glyph(''), h('span', { cls: 'chip' }, i < 0 ? o.text || '—' : options[i][1]), glyph('')], () => step(1), { ...o, aria: `${label}: ${i < 0 ? o.text || '' : options[i][1]}` });
  e.step = step; return e;
};
const stepper = (label, value, { min, max, step }, set, o = {}) => {
  const text = o.text ?? String(value);
  const track = h('span', { cls: 'track', style: `--at:${(value - min) / (max - min || 1)}` });
  const e = row(label, [o.mark && dot('mark'), track, h('span', { cls: 'chip num' }, text)], null,
    { ...o, range: { min, max, value, text } });
  const adjust = next => {
    const bounded = Math.min(max, Math.max(min, next));
    if (!o.off && bounded !== value) set(bounded);
    else S.play('deny', e);
  };
  e.addEventListener('click', ev => {
    const r = track.getBoundingClientRect();
    if (!o.off && ev.detail && r.width && ev.clientX >= r.left - 12 && ev.clientX <= r.right + 12)
      adjust(Math.round((min + (ev.clientX - r.left) / r.width * (max - min)) / step) * step);
  });
  e.step = direction => adjust(Math.round((value + direction * step) * 1e6) / 1e6);
  e.rangeEnd = end => adjust(end ? max : min);
  e.slides = true;
  return e;
};

/* ---------- The two-level page: a list at the side, its rows, one line of help ---------- */
const shellOf = (name, items, title, body, foot) => {
  let group;
  return [h('div', { cls: 'shell' }, h('nav', { cls: 'side panel', 'aria-label': name }, name && h('p', {}, name), items.flatMap(x => { const head = x.group !== group && x.group ? h('h3', {}, x.group) : null; group = x.group; return [head, h('button', { 'data-id': x.id, 'aria-current': x.on ? 'page' : null, onclick: e => { if (x.on) { const r = layerRow(); return r && go(r); } e.currentTarget.focus({ preventScroll: true }); x.pick(); } }, x.ic && icon(x.ic), x.title)]; })), h('div', { cls: 'col' }, h('h1', {}, title), h('div', { cls: 'list' }, body), h('p', { cls: 'help', 'aria-live': 'polite' }), foot))];
};
const layerRow = () => focusable($('.list', top().el))[0];
const shellActions = (layer, up) => {
  layer.focus = l => $('.side [aria-current]', l.el)?.focus({ preventScroll: true });
  layer.move = (dir, a) => {
    if (a.closest('.side')) {
      if (dir === 'right') { const r = layerRow(); if (r) go(r); return true; }
      if (dir === 'up' || dir === 'down') { const list = focusable($('.side', layer.el)), n = list[list.indexOf(a) + (dir === 'up' ? -1 : 1)]; if (n) { go(n); n.click(); } else S.play('deny', a); return true; }
      return true;
    }
    if (dir === 'left' || dir === 'right') { if (a.step && a.getAttribute('aria-disabled') !== 'true') { a.step(dir === 'left' ? -1 : 1); return true; } if (a.closest('.draft')) return false; if (dir === 'left') { layer.focus(layer); S.move(a); return true; } return true; }
    const list = focusable($('.col', layer.el)), n = list[list.indexOf(a) + (dir === 'up' ? -1 : 1)]; if (n) go(n); else S.play('deny', a); return true;
  };
  layer.actions = { b: () => { if (!document.activeElement.closest('.side')) { S.play('back'); layer.focus(layer); } else if (up) up(); else { S.play('back'); pop(); } }, lb: () => layer.turn?.(-1), rb: () => layer.turn?.(1) };
  layer.turn = d => { const list = focusable($('.side', layer.el)), i = list.findIndex(x => x.hasAttribute('aria-current')), n = list[i + d]; if (n) { S.play('confirm', n); n.focus({ preventScroll: true }); n.click(); } };
  layer.hints = () => [[['b', t('Back'), () => act('b')]], [['lb', t('Previous tab'), () => layer.turn(-1)], ['rb', t('Next'), () => layer.turn(1)], aHint()]];
};

/* ---------- A short panel at the right edge, over the page it belongs to (OortSidePanel): a title, its rows, one line of help ----------
   `title` is a function where it can change while the panel is open: a game renamed in All settings. */
const aside = (title, draw, more = {}) => {
  const layer = { el: h('section', { cls: 'veil aside', role: 'dialog' }), over: true, aside: true, actions: {}, ...more };
  const body = () => { const name = typeof title === 'function' ? title() : title; layer.el.setAttribute('aria-label', name); return h('div', { cls: 'col' }, h('h1', {}, name), h('div', { cls: 'list' }, draw()), h('p', { cls: 'help', 'aria-live': 'polite' })); };
  layer.draw = layer.refresh = layer.redraw = () => again(layer, body);
  layer.focus = l => { const e = l.keep && $(`[data-id="${CSS.escape(l.keep)}"]`, l.el); e ? e.focus({ preventScroll: true }) : first(l); };
  layer.hints = () => [[['b', t('Back'), () => act('b')]], [aHint()]];
  layer.el.addEventListener('click', e => { if (e.target === layer.el) act('b'); });
  layer.el.append(body()); S.play('open'); return push(layer);
};

/* ---------- Profiles ---------- */
const selectProfile = (p, done) => { if (held()) return; const take = async pin => { const list = await ask('profiles.select', { profile: p.id, pin }); await reload(); await done(list); await removing.finish(); }; if (p.locked) type(t('Use four digits.'), '', take, true); else take().catch(e => deny(document.activeElement, because(e))); };
const openProfiles = async () => {
  let people = await ask('profiles');
  const layer = { el: h('section', { cls: 'veil dialog', role: 'dialog', 'aria-label': t('Switch profile') }), over: true };
  const draw = () => h('div', {}, h('h1', {}, t('Switch profile')), h('div', { cls: 'rows' }, people.list.map(p => row(p.name, [p.locked && icon('lock'), p.id === people.active && icon('done')], () => p.id === people.active ? act('b') : selectProfile(p, async list => { people = list; apply(await ask('view')); while (layers.length > 1) pop(); homeLayer.redraw(); }), { id: p.id, ic: 'person', pick: true }))));
  layer.el.append(draw()); layer.keep = people.active; layer.focus = l => restore({ ...l, focus: first, keep: people.active });
  layer.hints = () => [[['b', t('Back'), () => act('b')]], [aHint()]];
  S.play('open'); push(layer);
};

/* ---------- The menu: one row of icons along the bottom, its cards above them (the Mac app's MenuOverlayView) ---------- */
const openMenu = async () => {
  if (top().menu) return pop();
  // working: information is still looked for online, as the core says it.
  const under = top(), people = await ask('profiles').catch(() => ({ list: [] })), me = people.list.find(p => p.id === people.active);
  const working = (await ask('integrations', { at: 'activity' }).catch(() => ({}))).working;
  if (top() !== under || !isPage(under)) return;
  const items = menuOf({ people: people.list.length, abilities });
  const run = {
    controllers: () => openSettings('controllers'), switch: () => openProfiles(), edit: () => openSettings('account'), theme: () => openSettings('appearance'), add: () => openAdd(), sources: () => openSettings('home'),
    refresh: async () => { await reload(true); refaces(); homeLayer.redraw(); S.play('success'); card(h('strong', {}, t('Library refreshed')), t('%lld games in your library', L.total)); },
    fullscreen: () => setFullscreen(!full), hide: () => invoke('hide').catch(() => {}), restart: askRestart, quit: askQuit, activity: () => openActivity(), settings: () => openSettings(),
  };
  const layer = { el: h('section', { cls: 'veil menu', role: 'dialog', 'aria-label': t('Control center') }), over: true, menu: true };
  let open = null;
  const choose = id => { S.play('confirm'); layer.close(); run[id](); };
  const orb = (x, i) => h('button', { cls: 'orb', 'data-id': x.id, 'aria-label': t(x.title), 'aria-haspopup': x.entries ? 'menu' : null, 'aria-expanded': x.entries ? false : null, onclick: () => x.entries ? (open === i ? shut() : show(i)) : choose(x.id) },
    h('span', { cls: 'name' }, x.id === 'profile' && me ? [me.name, h('small', {}, t('Profile'))] : t(x.title)), h('span', { cls: 'circle' }, icon(x.icon), x.id === 'activity' && (preparing || working || removing.now) && h('i', { cls: 'dot ok' })));
  const bar = h('div', { cls: 'orbs' }, items.map(orb)), pills = h('div', { cls: 'pills', role: 'menu' });
  const orbs = () => [...bar.children];
  const label = x => x.id === 'fullscreen' && full ? t('Leave full screen') : t(x.title);
  const show = i => {
    open = i; S.play('open');
    fill(pills, items[i].entries.map(x => key(label(x), () => choose(x.id), { ic: x.icon, id: x.id })));
    pills.style.setProperty('--from', i - (items.length - 1) / 2);
    orbs().forEach((o, n) => { o.classList.toggle('open', n === i); if (items[n].entries) o.setAttribute('aria-expanded', n === i); });
    bar.classList.add('holding'); layer.el.classList.add('deep'); pills.firstElementChild.focus({ preventScroll: true }); hints();
  };
  const shut = quiet => { const i = open; if (i == null) return; open = null; fill(pills); bar.classList.remove('holding'); layer.el.classList.remove('deep'); orbs().forEach((o, n) => { o.classList.remove('open'); if (items[n].entries) o.setAttribute('aria-expanded', false); }); if (!quiet) { S.play('back'); orbs()[i].focus({ preventScroll: true }); } };
  const step = d => { const list = orbs(), i = open ?? list.indexOf(document.activeElement); shut(true); const n = list[i + d]; if (n) go(n); else { list[i]?.focus(); S.play('deny', list[i]); } };
  layer.close = () => { if (top() === layer) pop(); };
  layer.focus = () => orbs()[Math.max(0, items.findIndex(x => x.id === 'power'))].focus({ preventScroll: true });
  layer.move = (dir, a) => {
    if (open != null) { const list = [...pills.children], n = list[list.indexOf(a) + (dir === 'up' ? -1 : dir === 'down' ? 1 : NaN)]; if (n) go(n); else if (dir === 'down') shut(); else S.play('deny', a); return true; }
    if (dir === 'left' || dir === 'right') step(dir === 'left' ? -1 : 1);
    else if (dir === 'up' && items[orbs().indexOf(a)]?.entries) show(orbs().indexOf(a)); else S.play('deny', a);
    return true;
  };
  layer.actions = { b: () => { if (open != null) return shut(); S.play('back'); layer.close(); }, home: () => { S.play('back'); layer.close(); }, lb: () => step(-1), rb: () => step(1) };
  layer.hints = () => [[['b', open != null ? t('Back') : t('Close'), () => act('b')]], [['lb', t('Previous'), () => step(-1)], ['rb', t('Next'), () => step(1)], ['a', t('Select')]]];
  layer.el.addEventListener('click', e => { if (e.target === layer.el) act('b'); });
  layer.el.append(pills, bar);
  S.play('open'); push(layer);
};
/* What Oort does now, and the last games played. */
const openActivity = async () => {
  let now = [], last = [];
  const read = async () => {
    // The core's rows: information still looked for online, what Steam still downloads.
    const [integrations, folders, recent] = [(await ask('integrations', { at: 'activity' }).catch(() => ({ entries: [] }))).entries, await ask('folders'), await ask('library', { tab: 'Recently played', sort: 'recent' })];
    const leaves = removing.now;
    now = [
      leaves && row(t('%@ leaves your library', leaves.name), t('Undo'), () => { if (removing.undo()) S.play('confirm'); layer.refresh(); }, { id: 'leaving', ic: 'delete', sub: t('%@ s', leaves.seconds) }),
      preparing && row(game(preparing.id)?.name || t('Getting ready…'), percent(preparing.value), () => openDetail(preparing?.id ?? now.id), { id: 'preparing', ic: 'build', sub: preparing.text || t('Getting ready…') }),
      ...integrations.map(e => entryRow(e, null, { chevron: false })),
      ...folders.folders.filter(f => !f.found).map(f => row(f.path, [t('Not found'), dot('bad')], () => openSettings('home'), { id: 'f' + f.key, ic: 'folder' })),
    ].filter(Boolean);
    last = recent.games.slice(0, 5);
  };
  await read();
  const layer = sheet(() => t('Activity center'), () => [h('div', {}, h('h2', {}, t('In progress')), now.length ? h('div', { cls: 'rows' }, now) : h('p', { cls: 'say' }, t('No activity'))), last.length > 0 && h('div', {}, h('h2', {}, t('Recently played')), h('div', { cls: 'rows' }, last.map(g => row(g.name, duration(g.seconds), () => openDetail(g.id), { id: g.id, ic: 'play', sub: day(g.last) }))))], { activity: true });
  const draw = layer.refresh;
  layer.refresh = async () => { await read(); if (layers.includes(layer)) draw(); };
  layer.redraw = layer.refresh;
  layer.back = () => { restore(layer); return layer.refresh(); };
};

/* ---------- Controls: the pad in hand, and what each button, key and gesture does ---------- */
const controls = kind => {
  const names = padNames(kindNames(kind), kind === 'playstation' ? pad?.name : ''), hold = x => t('Hold: %@', x);
  return [['up', '✚', t('Move')], ['a', 'a', t('Select')], ['b', 'b', t('Back')], ['x', 'x', t('Details')], ['y', 'y', t('Search')], ['l', 'lb', t('Previous tab')], ['r', 'rb', t('Next')], ['zl', 'lt', t('First')], ['zr', 'rt', t('Last')], ['l3', 'ls', t('Search')], ['r3', 'rs', t('Sort and filter')], ['view', 'view', t('Change view'), hold(t('Search'))], ['menu', 'menu', t('Options'), hold(t('Control center'))], ['home', 'home', t('Control center'), hold(t('Settings'))]]
    .map(([button, name, title, held]) => ({ button, name: names[name] ?? name, title, hold: held }));
};
const controlsMap = kind => padMap({ kind, entries: controls(kind), live, label: t('What each button does'), quiet: root.hasAttribute('data-still') });
const openControls = () => {
  let kind = padKind(pad?.name);
  const facts = list => h('dl', { cls: 'facts' }, list.map(([a, b]) => h('div', {}, h('dt', {}, b), h('dd', {}, a))));
  sheet(() => t('Controls'), layer => [
    h('div', { cls: 'rows' }, chooser(t('Controller'), KINDS.map(k => [k, KIND_NAMES[k]]), kind, k => { kind = k; layer.refresh(); }, { id: 'kind', ic: 'gamepad' })),
    controlsMap(kind),
    h('div', { cls: 'boxes' }, h('div', { tabindex: '0', cls: 'box panel', 'data-id': 'keys' }, h('h2', {}, t('Keyboard')), facts([[t('Move'), t('Arrow keys')], [t('Select'), '⏎'], [t('Back'), backKey()], [t('Details'), 'X, Ctrl D'], [t('Options'), 'Ctrl O, M'], [t('Search'), 'Y, Ctrl F'], [t('Control center'), 'Ctrl K, H'], [t('Settings'), 'Ctrl ,'], [t('Add game'), 'Ctrl N'], [t('Play'), 'Ctrl ⏎'], [t('Change view'), 'V'], [t('Sort and filter'), 'F3'], [t('Interface size'), 'Ctrl +, Ctrl −, Ctrl 0'], abilities.includes('fullscreen') && [t('Fullscreen'), 'F11']].filter(Boolean))),
    h('div', { tabindex: '0', cls: 'box panel', 'data-id': 'mouse' }, h('h2', {}, t('Mouse and touch')), facts([[t('Choose a game'), t('Click, or touch it')], [t('Play'), t('Double-click, or touch it again')], [t('Options'), t('Right click, or keep a finger on it')], [t('Next or previous game'), t('Wheel, or swipe')]]))),
  ]);
};

/* ---------- Settings ---------- */
/* Whether the game that runs is in this folder. */
const inUse = async folder => { if (!playing) return false; const at = (await ask('game', { id: playing.id })).folder, sep = folder.includes('\\') ? '\\' : '/'; return (at + sep).startsWith(folder.endsWith(sep) ? folder : folder + sep); };
const section = id => t(['Settings navigation', id].join(': '));
const openSettings = async (start = 'general') => {
  if (typeof start !== 'string') start = 'general';
  const open = layers.find(l => l.settings); if (open) return open === top() ? open.go(start) : S.play('deny');
  const icons = { general: 'settings', appearance: 'palette', sound: 'volume', controllers: 'gamepad', account: 'person', home: 'collections', library: 'image', integrations: 'puzzle', about: 'info' };
  let online = await ask('online'), page = await ask('settings'), folders = await ask('folders'), people = await ask('profiles'), cat = start, sub = null;
  let updating = 0;
  const layer = { el: h('section'), page: true, settings: true, pending: () => page.pending || updating > 0 };
  const take = async (p, redraw = true) => {
    updating++;
    try { page = await p; apply(page.view); if (redraw) again(layer, draw); }
    finally { updating--; }
  };
  const set = (id, value) => take(ask('settings.set', { id, value })).catch(e => deny(document.activeElement, because(e)));
  const label = (r, v) => r.id === 'removeUndoDelay' ? v === '0' ? t('Undo time: None') : v === '60' ? t('%@ min', 1) : t('%@ s', v) : r.id === 'colorThemeID' ? (PALETTES.find(p => p[0] === v) || [, v])[1] : optionText(r.id, r.options.find(o => o.value === v) || { label: String(v) });
  // The languages are a list of their own under General: trying them one after the other would redraw everything each time.
  const LANGUAGES = 'appLanguage', languages = r => h('div', { cls: 'rows', role: 'radiogroup', 'aria-label': t(r.title) }, r.options.map(o => row(optionText(r.id, o), r.value === o.value && icon('done'),
    () => { S.play('confirm', document.activeElement); set(r.id, o.value); }, { id: 'language-' + o.value, lang: o.value === 'auto' ? null : o.value, role: 'radio', checked: r.value === o.value, help: t('Automatic follows your PC’s language.') })));
  const subject = c => sub === LANGUAGES ? { title: 'App language', rows: [] } : c.subjects.find(x => x.id === sub);
  const openLanguages = value => { S.play('open'); sub = LANGUAGES; again(layer, draw, 'language-' + value); };
  const draft = r => {
    const o = { id: r.id, help: [r.about && t(r.about), r.pending && t('Was: %@', r.kind === 'toggle' ? t(r.saved ? 'On' : 'Off') : r.kind === 'choice' ? label(r, r.saved) : show(r, r.saved))].filter(Boolean).join(' '), mark: r.pending };
    if (r.kind === 'toggle') return row(t(r.title), [r.pending && dot('mark'), h('span', { cls: 'sw' })], () => { S.play('confirm', document.activeElement); set(r.id, !r.value); }, { ...o, role: 'switch', checked: r.value });
    if (r.kind === 'slider') return stepper(t(r.title), r.value, r, v => set(r.id, v), { ...o, text: show(r, r.value) });
    if (r.id === LANGUAGES) return row(t(r.title), [r.pending && dot('mark'), h('span', {}, label(r, r.value)), icon('chevron')], () => openLanguages(r.value), { ...o, sub: V.reportTranslation && t('Translated by AI, review in progress') });
    const options = r.id === 'colorThemeID' ? PALETTES.map(p => [p[0], p[1]]) : r.options.map(x => [x.value, label(r, x.value)]);
    return chooser(t(r.title), options, r.value, v => set(r.id, v), o);
  };
  const show = (r, v) => r.id === 'noteOctave' ? (v > 0 ? '+' : '') + v : percent(v);
  const extra = {
    home: () => [h('div', {}, h('h2', {}, t('Game folders')), h('div', { cls: 'rows' }, folders.folders.map(f => row(f.path, [f.found ? t('%lld games', f.games) : t('Not found'), dot(f.found ? 'ok' : 'bad')], async () => await inUse(f.path) ? held() : confirm(t('Remove this folder?'), t('%@ leaves the library. Nothing is deleted from the disk.', f.path), t('Remove'), async () => { folders = await ask('folders.remove', { path: f.key }); await reload(); again(layer, draw); }), { id: 'f' + f.key, ic: 'folder', help: t('Select to remove it from the library.') })), row(t('Add a folder'), icon('add'), () => pickFolder(async () => { folders = await ask('folders'); again(layer, draw); }), { id: 'addfolder' }), row(t('Look again'), t('%lld games', L.total), async () => { await reload(true); folders = await ask('folders'); again(layer, draw); }, { id: 'rescan', ic: 'sync', help: t('Reads the game folders again.') }))),
      // The programs kept in the library, each to its options; Integrations' "Open programs" leads here (Settings, Home).
      folders.programs.length > 0 && h('div', {}, h('h2', { 'data-part': 'programs' }, t('Programs')), h('div', { cls: 'rows' }, folders.programs.map(p => row(p.name, p.found ? icon('chevron') : [t('Not found'), dot('bad')], () => p.id && openOptions(p.id), { id: 'prog-' + p.key, ic: 'terminal', sub: p.path })),
        row(t('Add a program'), icon('add'), () => openProgram('', async () => { folders = await ask('folders'); again(layer, draw); }), { id: 'addprog' })))],
    account: () => [h('div', { cls: 'rows' }, people.list.map(p => row(p.name, [p.locked && icon('lock'), p.id === people.active && icon('done')], () => p.id === people.active ? type(t('Name'), p.name, async name => { people = await ask('profiles.rename', { profile: p.id, name }); again(layer, draw); }) : choose(p), { id: 'p' + p.id, ic: 'person', help: p.id === people.active ? t('Select to rename it.') : t('Select to play as this profile.') })), row(t('New profile'), icon('add'), () => type(t('Name'), '', async name => { people = await ask('profiles.add', { name }); again(layer, draw); }), { id: 'newp' }))],
    general: () => [h('div', { cls: 'rows' }, abilities.includes('fullscreen') && row(t('Fullscreen'), h('span', { cls: 'sw' }), () => { S.play('confirm', document.activeElement); setFullscreen(!full); }, { id: 'full', ic: 'monitor', role: 'switch', checked: full, help: t('Right now. F11 does the same.') }), row(t('Guided setup'), icon('chevron'), () => openGuide(), { id: 'guide', ic: 'checklist', help: t('Reopen the guided setup without resetting your library.') }), abilities.includes('quit') && row(t('Quit Oort NX'), '', askQuit, { id: 'quit', ic: 'power' }))],
    controllers: () => [h('div', {}, controlsMap(padKind(pad?.name)), h('div', { cls: 'rows' }, row(t('Controls'), icon('chevron'), () => openControls(), { id: 'controls', ic: 'gamepad', help: t('What each button, key and gesture does.') })))],
    integrations: () => h('section', { cls: 'screen-settings-group' },
      h('h2', {}, t('Settings subject: sources')),
      h('div', { cls: 'rows' }, row(t('All integrations'), t('Open'), openIntegrations,
        { id: 'all-integrations', help: t('See what each one reads, writes and sends.') }))),
    about: () => [h('div', {}, h('div', { cls: 'rows' }, row(t('Version'), [version, icon('link')], () => link('https://github.com/sofianbll/oort-nx/releases'), { id: 'version', help: t('Opens the page of versions in your browser. Oort NX does not look by itself.') }), row(t('Logs'), icon('folder'), openLogs, { id: 'logs', help: t('What games said the last time they ran.') }), row(t('Open project docs'), icon('link'), () => link('https://github.com/sofianbll/oort-nx'), { id: 'docs' }))), h('div', {}, h('h2', {}, t('Credits')), h('div', { cls: 'rows' }, [['RecompLauncher SDK', t('The recomplauncher.json format, by Ripalda (MIT)'), 'https://github.com/elripalda/RecompLauncher-SDK'], ['Padwake', t('Following a game’s processes on Windows, by ddoinn (MIT)'), 'https://github.com/ddoinn/padwake'], ['Arcane, Selene', t('The app and the interface Oort NX comes from, by Bium23 and Matthew Silva (MIT)'), 'https://github.com/sofianbll/oort-nx']].map(([a, b, url]) => row(a, icon('link'), () => link(url), { id: a, sub: b })))), h('p', { cls: 'say' }, online.on ? t('No account, no telemetry. Only the names of your games go out, to find their information online: Integrations turns it off.') : t('Everything stays on this computer: no account, no telemetry, no data sent.'))],
  };
  const choose = p => selectProfile(p, async list => { people = list; await take(ask('settings'), false); again(layer, draw); });
  layer.go = to => { cat = to; sub = null; layer.keep = 'c-' + to; again(layer, draw); layer.focus(layer); };
  layer.fullChanged = () => cat === 'general' && again(layer, draw);
  const draw = () => {
    const c = page.categories.find(x => x.id === cat), s = sub && subject(c);
    const title = s ? t(s.title) : section(cat);
    const own = (s || c).rows, body = [sub === LANGUAGES && languages(c.rows.find(r => r.id === sub)), own.length && h('div', { cls: 'rows' }, own.map(r => [draft(r), r.id === LANGUAGES && V.reportTranslation && row(t('Report a translation error'), icon('link'), () => link(V.reportTranslation), { id: 'reportTranslation', help: t('Opens a page on GitHub, in your browser. Oort NX sends nothing by itself.') })])), !s && c.subjects.length && h('div', { cls: 'rows' }, c.subjects.map(x => row(t(x.title), icon('chevron'), () => { S.play('open'); sub = x.id; layer.keep = null; again(layer, draw); layerRow()?.focus(); }, { id: 'sub-' + x.id }))), !s && extra[cat]?.()];
    const foot = page.pending && h('div', { cls: 'draft panel' }, h('p', {}, t('%lld changes to save', page.changes.length)), key(t('Leave without saving'), async () => { S.play('back'); await take(ask('settings.discard'), false); pop(); }, { id: 'discard' }), key(t('Save'), () => { S.play('success'); take(ask('settings.save')); }, { id: 'save' }));
    return shellOf(null, page.categories.map(x => ({ id: 'c-' + x.id, title: section(x.id), ic: icons[x.id], group: x.group && t(x.group), on: x.id === cat, pick: () => { cat = x.id; sub = null; again(layer, draw); } })), title, body, foot);
  };
  shellActions(layer, () => {
    if (!page.pending) { S.play('back'); return pop(); }
    dialog(t('Save your changes?'), page.changes.length === 1 ? t('One setting changed.') : t('%lld settings changed.', page.changes.length), [[t('Save'), async () => { await take(ask('settings.save'), false); S.play('success'); pop(); }], [t('Leave without saving'), async () => { await take(ask('settings.discard'), false); pop(); }, 'danger'], [t('Keep editing'), () => {}]]);
  });
  const b = layer.actions.b;
  layer.actions.b = () => { if (sub && !document.activeElement.closest('.side')) { const was = sub === LANGUAGES ? sub : 'sub-' + sub; sub = null; S.play('back'); layer.keep = was; again(layer, draw); $(`[data-id="${was}"]`, layer.el)?.focus(); } else b(); };
  layer.actions.x = () => { const c = page.categories.find(x => x.id === cat), rows = (sub && subject(c) || c).rows, sections = [...new Set(rows.filter(r => r.changed).map(r => r.section))]; if (!sections.length) return S.play('deny'); (async () => { for (const section of sections) await take(ask('settings.reset', { section }), false); S.play('confirm'); again(layer, draw); })(); };
  const baseHints = layer.hints;
  layer.hints = () => { const [l, r] = baseHints(); const c = page.categories.find(x => x.id === cat), rows = (sub && subject(c) || c).rows; return [l, [rows.some(r => r.changed) && ['x', t('Reset group'), layer.actions.x], ...r]]; };
  layer.redraw = () => again(layer, draw);
  layer.back = () => { restore(layer); (async () => { [folders, online] = await Promise.all([ask('folders'), ask('online')]); if (layers.includes(layer)) await take(ask('settings')); })(); };
  layer.gone = async () => { await reload(); TABS.includes(tab) || (tab = TABS[0]); homeLayer.redraw(); };
  layer.el.append(...draw());
  S.play('open'); push(layer);
};

/* Settings, Home, at its list of programs: the Settings page already open below is the one shown. */
const openPrograms = async () => {
  const open = layers.find(l => l.settings);
  if (open) { while (top() !== open) pop(); open.go('home'); } else await openSettings('home');
  const r = $('[data-part=programs]+.rows .row', top().el); if (r) go(r);
};

/* ---------- Sort and filter: beside the games they change. A choice applies at once and the panel stays (LibrarySortMenu) ---------- */
const openSort = () => {
  const sorts = () => [['recent', t('Sort: Recent')], ['name', t('Sort: Name')], ['added', t('Sort: Recently added')], ['playtime', t('Sort: Playtime')]];
  const shows = () => [['All games', t('All games')], ['Not played yet', t('Not played yet')], ['Already played', t('Already played')]];
  // The game the player was on is chosen again when it is back in the list.
  const from = selected, part = (title, list, now, take) => h('div', { role: 'radiogroup', 'aria-label': title }, h('h2', {}, title), h('div', { cls: 'rows' }, list.map(([id, name]) => row(name, id === now && icon('check'), async () => {
    S.play('confirm', document.activeElement); await take(id); await reload(); if (game(from)) selected = from; homeLayer.redraw(); layer.draw();
  }, { id, pick: true, role: 'radio', checked: id === now }))));
  const layer = aside(() => t('Sort and filter'), () => [part(t('Sort games'), sorts(), V.sort, async id => { await remember({ sort: id }); V.sort = id; }), part(t('Games shown'), shows(), gamesShown, id => { gamesShown = id; })], { keep: V.sort });
  layer.actions.rs = () => act('b');
};

/* ---------- Search, and the keys to type with a controller ---------- */
/* Letters, capitals (one, or kept), marks; for a code, digits only. It shows when a controller or a finger may need it. */
const LETTERS = [...'abcdefghijklmnopqrstuvwxyz0123456789-'], MARKS = [...'àâäãåæçéèêëîïíñôöóõœùûüúÿß.,\'":!?&()/'];
const wantsKeys = () => !!pad || hand.now === 'touch';
const keyboard = ({ put, erase, done, digits }) => {
  const el = h('div', { cls: 'keyboard' + (digits ? ' digits' : '') });
  let capital = 0, marks = false;
  const turn = keep => { draw(); $(`[data-id=${keep}]`, el)?.focus({ preventScroll: true }); };
  const letter = c => { const s = capital && c !== 'ß' ? c.toLocaleUpperCase(language) : c; return key(s, () => { put(s); if (capital === 1) { capital = 0; turn('k' + c.codePointAt(0)); } }, { id: 'k' + c.codePointAt(0) }); };
  const tail = () => [key('', erase, { ic: 'backspace', aria: t('Erase'), id: 'erase' }), key('', done, { ic: 'done', aria: t('Done'), id: 'ok' })];
  const draw = () => digits ? fill(el, [...'123456789'].map(c => key(c, () => put(c))), tail()[0], key('0', () => put('0')), tail()[1])
    : fill(el, (marks ? MARKS : LETTERS).map(letter), tail(),
      h('div', { cls: 'wide' }, key(t('Shift'), () => { capital = (capital + 1) % 3; turn('shift'); }, { id: 'shift', cls: ['', 'lit', 'lit kept'][capital], pressed: capital > 0 }), key(t('Space'), () => put(' '), { id: 'space', cls: 'space' }), key(marks ? 'abc' : 'é & ?', () => { marks = !marks; turn('marks'); }, { id: 'marks', aria: marks ? t('Letters') : t('Accents and signs') })));
  draw(); return el;
};
const openSearch = () => {
  if (top().search) return;
  const input = h('input', { type: 'text', placeholder: t('Find a game'), 'aria-label': t('Find a game'), autocomplete: 'off', spellcheck: 'false', 'data-id': 'q' }), found = h('div', { cls: 'found', 'aria-live': 'polite' }), keys = h('div');
  const layer = { el: h('section', { cls: 'veil', role: 'search' }, h('div', { cls: 'find' }, h('label', { cls: 'field' }, icon('search'), input), keys, found)), over: true, search: true };
  const open = g => { S.play('confirm'); pop(); showAll(); selected = g.id; reload().then(() => { while (layers.length > 1) pop(); homeLayer.redraw(); }); };
  let turn = 0;
  const look = async () => { const me = ++turn, q = input.value.trim(), r = q ? (await ask('library', { search: q, sort: 'name' })).games.slice(0, 12) : []; if (me !== turn) return; hints(); found.replaceChildren(...(r.length ? r.map(g => h('button', { cls: 'tile', 'data-id': g.id, onclick: () => open(g) }, face(g, 'icon'), g.name)) : q ? [h('p', { cls: 'say' }, t('No games match.'))] : [])); };
  input.addEventListener('input', look);
  input.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); found.querySelector('button')?.click(); } });
  const erase = () => { input.value = input.value.slice(0, -1); look(); }, clear = () => { input.value = ''; look(); };
  let drawn = null;
  layer.padChanged = layer.handChanged = () => { if (drawn === wantsKeys()) return; drawn = wantsKeys(); keys.replaceChildren(...(drawn ? [keyboard({ put: c => { input.value += c; look(); }, erase, done: () => { const e = found.querySelector('button'); e ? go(e) : S.play('deny'); } })] : [])); hints(); };
  layer.padChanged(); layer.focus = () => (wantsKeys() && hand.now !== 'keys' && hand.now !== 'mouse' ? focusable(keys)[0] : input).focus();
  layer.hints = () => [[['b', t('Close'), () => act('b')]], [...(inPad() && input.value ? [['x', t('Erase'), erase], ['y', t('Clear all'), clear]] : []), document.activeElement?.closest('.found') ? ['a', t('Open')] : aHint()]];
  layer.actions = { x: erase, y: clear };
  S.play('open'); push(layer);
};
/* One line of text, by keyboard or controller. */
const type = (title, value, done, digits) => {
  const input = h('input', { type: 'text', value, 'aria-label': title, inputmode: digits ? 'numeric' : null, maxlength: digits ? 4 : 40, 'data-id': 'q', autocomplete: 'off', spellcheck: 'false' });
  const ok = async () => { try { await done(input.value.trim()); S.play('success'); pop(); } catch (e) { deny(input, because(e)); $('p', layer.el).textContent = because(e); } };
  const layer = { el: h('section', { cls: 'veil dialog typing', role: 'dialog', 'aria-label': title }), over: true }, keys = h('div');
  const put = c => { if (input.value.length < input.maxLength && (!digits || /\d/.test(c))) input.value += c; hints(); }, erase = () => { input.value = input.value.slice(0, -1); hints(); }, clear = () => { input.value = ''; hints(); };
  layer.el.append(h('div', {}, h('h1', {}, title), h('label', { cls: 'field' }, input), h('p', { 'aria-live': 'polite' }), keys, h('div', { cls: 'keys' }, key(t('Cancel'), () => pop()), key(t('Save'), ok))));
  input.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); ok(); } });
  let drawn = null;
  layer.padChanged = layer.handChanged = () => { if (drawn === wantsKeys()) return; drawn = wantsKeys(); keys.replaceChildren(...(drawn ? [keyboard({ put, erase, done: ok, digits })] : [])); hints(); };
  layer.padChanged();
  layer.focus = () => { (wantsKeys() && hand.now !== 'keys' && hand.now !== 'mouse' ? focusable(keys)[0] : input).focus(); };
  layer.actions = { x: erase, y: clear };
  layer.hints = () => [[['b', t('Back'), () => act('b')]], [...(inPad() && input.value ? [['x', t('Erase'), erase], ['y', t('Clear all'), clear]] : []), aHint()]];
  push(layer);
};

/* ---------- Dialog: a short question, as the Mac's ----------
   `keys` go from the advised answer to the way back, last; answers.js says where each stands. `focus` is the one chosen first:
   never one that loses something. A list of texts makes one paragraph each. `long` is for a text to read rather than a question. */
const dialog = (title, text, keys, { focus = 0, long } = {}) => {
  const texts = [text].flat().filter(Boolean).map((x, i) => h('p', { id: `dialog-message-${layers.length}${i ? '-' + i : ''}` }, x));
  const answers = keys.map(([label, run, cls = '']) => ({ danger: cls === 'danger', el: key(label, async () => { pop(); await run(); }, { cls }) }));
  const { column, groups } = arrange(answers), layer = { el: h('section', { cls: 'veil dialog' + (long ? '' : ' screen-question') + (column ? ' stack' : ''), role: 'alertdialog',
    'aria-modal': true, 'aria-label': title, 'aria-describedby': texts.map(p => p.id).join(' ') || null }), over: true };
  if (!long) layer.dialogHints = h('div', { cls: 'screen-dialog-hints', 'aria-hidden': 'true', onmousedown: e => e.preventDefault() });
  layer.el.append(h('div', {}, h('h1', {}, title), texts,
    h('div', { cls: 'keys' }, long ? answers.map(a => a.el) : groups.map(group => h('div', {}, group.map(a => a.el)))), layer.dialogHints));
  layer.focus = () => answers[focus]?.el.focus({ preventScroll: true });
  // On two lines for want of room, a row still reads, and moves, from left to right.
  const row = groups.flat().map(a => a.el);
  if (!long && !column) layer.move = (dir, active) => {
    if (dir !== 'left' && dir !== 'right') return false;
    const next = row[row.indexOf(active) + (dir === 'left' ? -1 : 1)];
    if (next) go(next); else S.play('deny', active);
    return true;
  };
  layer.hints = () => [[['b', long ? t('Back') : keys.at(-1)[0], () => act('b')]], [['a', t('Select'), long ? null : () => act('a')]]];
  S.play('notification'); return push(layer);
};
/* An action that is asked first: what it does, then the way back, already chosen. */
const confirm = (title, text, label, run, cls = 'danger', back = t('Cancel')) => dialog(title, text, [[label, run, cls], [back, () => {}]], { focus: 1 });

/* ---------- Choosing folders and files, without leaving the app ---------- */
/* The Mac app's two columns: the system's places, then the folder; its keys above and below. */
const PLACES = {
  start: ['rocket', () => t('Start menu')], home: ['folder', () => t('Home folder')], applications: ['rocket', () => t('Applications')], flatpak: ['rocket', () => t('Flatpak applications')],
  desktop: ['monitor', () => t('Desktop')], downloads: ['download', () => t('Downloads')], documents: ['folder', () => t('Documents')], drive: ['storage', p => system === 'windows' ? t('Drive %@', p.name) : t('Drive “%@”', p.name)], computer: ['storage', () => t('The whole computer')],
};
const FOLDER_ISSUES = { 'drive-missing': () => t('This drive is no longer there.'), 'folder-missing': () => t('Folder unavailable'), 'folder-closed': () => t('Oort NX cannot open this folder.') };
const fileSize = n => {
  const units = ['kilobyte', 'megabyte', 'gigabyte', 'terabyte']; let i = 0;
  n = n && Math.max(1, n / 1000); // as Explorer does, a file that holds something is never said to be empty
  while (n >= 1000 && i < units.length - 1) { n /= 1000; i++; }
  return new Intl.NumberFormat(language, { style: 'unit', unit: units[i], maximumFractionDigits: i > 0 && n < 10 ? 1 : 0 }).format(n);
};
const ofSteam = l => l?.kind === 'shortcut' && l.opens === 'Steam';
/* A shortcut or an entry of the menu, by what it opens. */
const linkText = l => l.kind === 'flatpak' ? t('Installed application · Flatpak') : l.found ? l.opens ? t('Shortcut · opens %@', l.opens) : t('Installed application')
  : !l.opens ? t('This shortcut could not be read.') : ofSteam(l) ? because('steam-gone') : t('Shortcut · the program is no longer there');
const pickFile = ({ title, extensions = [], folders = false, files = true, programs = false, done }) => {
  let at = { path: '', entries: [], parent: null }, places = [], hidden = false, waiting = false, searching = false, spelling = false, turn = 0, looking = Promise.resolve();
  const last = {}, layer = { el: h('section'), page: true, id: 'files' }, find = s => $(s, layer.el);
  const input = h('input', { type: 'text', autocomplete: 'off', spellcheck: 'false', 'data-id': 'q' }), keys = h('div');
  const nameField = () => { input.placeholder = t('Search this folder'); input.setAttribute('aria-label', t('Search this folder')); };
  // Only the last folder or search asked for is read: the ones it overtook are not waited for.
  const read = async (path, search = '') => {
    const me = ++turn, asked = hidden;
    await line.catch(() => {});
    if (me !== turn) return false;
    try {
      const next = await ask('files', { path, extensions, folders: folders && !files, programs, hidden, search });
      if (me !== turn) return false;
      at = { ...next, hidden: asked }; return true;
    } catch (e) { if (me === turn) { hidden = !!at.hidden; deny(document.activeElement, because(e)); } return false; }
  };
  const stop = () => { searching = spelling = false; input.value = ''; keys.replaceChildren(); };
  const openPath = async (path, from = null) => { if (!await read(path)) return; stop(); delete last['.list']; again(layer, draw, from); };
  const use = path => { S.play('confirm'); pop(); done(path); };
  const up = () => { S.play('back'); return openPath(at.parent, at.path); };
  const close = () => { S.play('back'); pop(); };
  const canSearch = () => at.path && !at.problem; // the list of drives is no folder
  const useThis = () => folders && at.path && !at.problem && use(at.path);

  /* Search: the names of this folder, as they are typed. */
  const look = () => { hints(); return looking = read(at.path, input.value).then(ok => { if (!ok) return; const inside = find('.list')?.contains(document.activeElement); fill(find('.list'), content()); find('.list').scrollTop = 0; if (inside) layer.focus(); hints(); }); };
  const erase = () => { input.value = input.value.slice(0, -1); look(); }, clear = () => { input.value = ''; look(); };
  const results = async () => { await looking; if (searching && !enter('.list')) S.play('deny', input); };
  const spell = on => {
    if (on === spelling) return;
    spelling = on; find('.sheet').classList.toggle('spelling', on);
    keys.replaceChildren(...(on ? [keyboard({ put: c => { input.value += c; look(); }, erase, done: results })] : [])); hints();
  };
  const search = () => {
    if (!canSearch()) return S.play('deny', document.activeElement);
    if (!searching) { searching = true; S.play('open'); again(layer, draw, 'q'); } else input.focus({ preventScroll: true });
    spell(wantsKeys());
    if (spelling && hand.now !== 'keys' && hand.now !== 'mouse') focusable(keys)[0]?.focus({ preventScroll: true });
  };
  const leaveSearch = async () => { S.play('back'); if (await read(at.path)) { stop(); again(layer, draw, last['.list'] ?? null); } };
  input.addEventListener('input', look);
  input.addEventListener('keydown', e => { if (e.key === 'Enter') { e.preventDefault(); results(); } });

  /* What the page shows. */
  const about = e => {
    if (e.folder) return e.hidden && t('Hidden folder');
    const size = e.size == null ? '' : fileSize(e.size), kind = /\.([^.\s]{1,8})$/.exec(e.name)?.[1] ?? '', image = /^appimage$/i.test(kind);
    return e.program && !image ? size && t('Program · %@', size) : [image ? 'AppImage' : kind.toUpperCase(), size].filter(Boolean).join(' · ');
  };
  const entry = e => row(e.name, e.folder && icon('chevron'), () => e.folder ? (S.play('open'), openPath(e.path)) : use(e.path), { id: e.path, ic: e.folder ? 'folder' : e.link ? 'rocket' : e.program ? 'terminal' : 'save', sub: e.link ? linkText(e.link) : about(e), off: e.link && !e.link.found, cls: e.hidden ? 'dim' : '' });
  const content = () => {
    const wayUp = at.parent != null && key(t('Up one folder'), up, { id: 'out' });
    if (at.entries.length) return [at.limit && h('p', { cls: 'say' }, t('Only the first %lld names show. Search to find the others.', at.limit.toLocaleString(language))), h('div', { cls: 'rows' }, at.entries.map(entry))];
    if (!at.problem && !('empty' in at)) return waiting ? [h('p', { cls: 'say', role: 'status' }, t('Reading folder…'))] : []; // not read yet
    return [h('p', { cls: 'say', role: 'status' }, FOLDER_ISSUES[at.problem]?.() ?? (at.empty ? t('This folder is empty.') : t('No matching files or folders.'))),
      h('div', { cls: 'keys' }, searching && !at.problem ? key(t('Clear all'), () => { clear(); search(); }, { id: 'out' }) : wayUp)];
  };
  const draw = () => h('div', { cls: 'sheet files' + (spelling ? ' spelling' : '') }, h('h1', {}, title()),
    h('div', { cls: 'where' }, h('p', { cls: 'sub' }, [at.place ? [PLACES[at.place.kind][1](), ...at.place.inside].join(' › ') : at.shown, folders && at.games > 0 && t('%lld games', at.games)].filter(Boolean).join(' · ')),
      at.parent != null && key(t('Up one folder'), up, { id: 'up' }), canSearch() && key(t('Search this folder'), search, { id: 'find' })),
    searching && [h('label', { cls: 'field' }, icon('search'), input), keys],
    h('div', { cls: 'two' },
      h('div', { cls: 'places' }, h('h2', {}, t('Places')), h('div', { cls: 'scrolls' }, h('div', { cls: 'rows' }, places.map(p => row(PLACES[p.kind][1](p), null, () => { S.play('open'); openPath(p.path); }, { id: 'place:' + p.path, ic: PLACES[p.kind][0] }))))),
      h('div', { cls: 'inside' }, h('h2', {}, t('In this folder')), h('div', { cls: 'list' }, content()))),
    h('div', { cls: 'keys tools' }, key(t('Cancel'), close, { id: 'cancel' }),
      at.path && !at.problem && key(system === 'windows' ? t('Open in Explorer…') : t('Open in Files…'), () => invoke('show_folder', { path: at.path }).catch(e => deny(document.activeElement, because(e))), { id: 'show' }),
      key(hidden ? t('Hide hidden files') : t('Show hidden files'), async () => { hidden = !hidden; if (await read(at.path, input.value)) again(layer, draw, 'hidden'); }, { id: 'hidden' }),
      folders && at.path && !at.problem && key(t('Choose this folder'), useThis, { id: 'this' })));

  /* Left and right change column; up and down stay in it, then reach the keys above and below. */
  const enter = (zone, quiet) => {
    const e = last[zone] && find(`${zone} [data-id="${CSS.escape(last[zone])}"]`) || find(`${zone} .row,${zone} .key,${zone} input`);
    if (e && quiet) { e.focus({ preventScroll: true }); e.scrollIntoView({ block: 'nearest' }); } else if (e) go(e);
    return !!e;
  };
  const ways = {
    '.places': { up: ['.where'], down: ['.tools'], right: ['.list', '.tools'] },
    '.list': { up: ['.field', '.where'], down: ['.tools'], left: ['.places'], right: ['.tools'] },
    '.where': { down: ['.field', '.list', '.places'], left: ['.places'] },
    '.field': { up: ['.where'], down: ['.keyboard', '.list', '.places'] },
    '.tools': { up: ['.list', '.places'], left: ['.places'] },
  };
  const zoneOf = e => Object.keys(ways).find(z => e.closest(z));
  layer.move = (dir, a) => {
    const zone = zoneOf(a), across = dir === 'left' || dir === 'right';
    if (!zone) return false;
    if (zone === '.field' && across) return true;
    const next = across === ['.where', '.tools'].includes(zone) && a[dir === 'up' || dir === 'left' ? 'previousElementSibling' : 'nextElementSibling'];
    if (next && next.matches('button')) go(next); else if (!(ways[zone][dir] || []).some(z => enter(z))) S.play('deny', a);
    return true;
  };
  const end = which => () => { const list = document.activeElement.closest('.rows'), e = list?.[which]; if (e) go(e); };
  // What is pressed stays where it is: the keys on screen leave once its folder opens.
  layer.onfocus = e => { const zone = zoneOf(e); if (zone) last[zone] = e.dataset.id; if (searching && zone && !e.matches(':active')) spell(zone === '.field' && wantsKeys()); };
  layer.padChanged = layer.handChanged = () => { if (document.activeElement === input) spell(wantsKeys()); };
  layer.focus = () => enter('.list', true) || enter('.places', true) || enter('.tools', true);
  // Back from the system's own window: the same place, as it is now. Drawn again only if it changed, for the press that comes back may be on a line.
  const seen = () => JSON.stringify([places, at], (_, v) => v && typeof v === 'object' && !Array.isArray(v) ? Object.entries(v).sort() : v);
  layer.refresh = async () => { const before = seen(); places = (await ask('files.places').catch(() => ({ places }))).places; if (await read(at.path, input.value) && seen() !== before) again(layer, draw); };
  // Another language chosen in the Settings opened over it: its field is not drawn again with the rest.
  layer.redraw = () => { nameField(); again(layer, draw); };
  const typing = () => spelling && input.value;
  layer.actions = {
    b: () => searching ? leaveSearch() : at.parent != null ? up() : close(), menu: close, lt: end('firstElementChild'), rt: end('lastElementChild'), ls: search,
    x: () => spelling ? erase() : useThis(), y: () => spelling ? clear() : search(),
  };
  layer.hints = () => {
    const e = document.activeElement, column = e?.closest?.('.places,.list');
    return [[['b', searching ? t('Back') : at.parent != null ? t('Up one folder') : t('Close'), layer.actions.b], !spelling && canSearch() && e !== input && ['y', t('Search'), search], (searching || at.parent != null) && ['menu', t('Close'), close]],
      [column && ['move', t('Change column')], typing() && ['x', t('Erase'), erase], typing() && ['y', t('Clear all'), clear], !spelling && folders && at.path && !at.problem && ['x', t('Choose this folder'), useThis], e?.matches('.row,.key') && ['a', t('Select')]]];
  };
  nameField(); layer.el.append(draw()); push(layer);
  (async () => {
    const wait = on => { waiting = on; if (!('empty' in at) && !at.entries.length) fill(find('.list'), content()); }, late = setTimeout(wait, 600, true);
    places = (await ask('files.places').catch(() => ({ places }))).places; await openPath('');
    clearTimeout(late); wait(false);
    if (folders) last['.tools'] = 'this'; // until then only Cancel could have the focus
  })();
};
const pickFolder = after => pickFile({ title: () => t('Choose a folder of game files'), folders: true, files: false, done: path => addFolder(path, after) });
const addFolder = async (path, after) => { try { const f = await ask('folders.add', { path }); showAll(); await reload(); if (after) await after(); else { selected = L.games[0]?.id ?? null; homeLayer.redraw(); } const n = f.folders.at(-1)?.games ?? 0; if (!n) dialog(t('No games were found in this folder.'), t('Games come as folders with a recomplauncher.json inside. The folder stays in the library and is read again at each start.'), [[t('Close'), () => {}]]); } catch (e) { deny(null, because(e)); } };
/* A folder or a program dropped on the window: as if it had been chosen there. One at a time. */
const dropped = async paths => {
  const path = paths?.[0]?.replaceAll('\\', '/');
  if (!path) return;
  if (!isPage()) return deny(null, t('Close this first, then drop it again.'));
  const from = top(), settings = layers.find(l => l.settings);
  if (settings?.pending()) return deny(null, t('Save or discard your settings changes first.'));
  const folder = await ask('files', { path, folders: true }).then(f => f && !f.problem).catch(() => false);
  if (top() !== from) return;
  if (settings?.pending()) return deny(null, t('Save or discard your settings changes first.'));
  if (!folder) return openProgram(path);
  return addFolder(path, () => {
    if (top() === from && !settings?.pending()) while (layers.length > 1) pop();
    selected = L.games[0]?.id ?? null;
    homeLayer.redraw();
  });
};

/* ---------- Adding ---------- */
/* A page over the library. Its title is asked for at each drawing: the language can change while it waits under Settings. */
const sheet = (title, draw, more = {}) => { const layer = { el: h('section'), page: true, ...more }; const body = () => h('div', { cls: 'sheet' }, h('h1', {}, title()), h('div', { cls: 'list' }, draw(layer)), h('p', { cls: 'help', 'aria-live': 'polite' })); layer.refresh = () => again(layer, body); layer.redraw = layer.refresh; layer.move = layer.move || ((dir, a) => a.step && (dir === 'left' || dir === 'right') ? (a.step(dir === 'left' ? -1 : 1), true) : false); layer.el.append(body()); layer.hints = layer.hints || (() => [[['b', t('Back'), () => act('b')]], [aHint()]]); S.play('open'); return push(layer); };
const openAdd = async () => { addable = (await ask('integrations', { at: 'add' }).catch(() => ({ entries: [] }))).entries; return sheet(() => t('Add game'), () => h('div', { cls: 'rows' }, addRows())); };
/* The programs of this computer's menu, read a part at a time: what the player asks meanwhile goes in between. */
let reading = null;
const findPrograms = () => reading ??= (async () => { let r = {}; do r = await ask('programs.found', { more: !!r.more }); while (r.more); return r.programs; })().catch(() => []).finally(() => { reading = null; });
/* Adding a program: the ones found on this computer, then the file picker. A file dropped on the window goes straight to its page. */
const openProgram = async (first, after) => {
  if (first) return openProgramPage(first, after);
  const from = top(), look = findPrograms(); let found = [];
  // A short menu is there at once. A long one comes in above, and the focus stays where it is.
  await Promise.race([look.then(all => { found = all; }), new Promise(r => setTimeout(r, 300))]);
  if (top() !== from) return;
  const end = which => () => go(focusable(list.el).at(which));
  const list = sheet(() => t('Add a program'), () => [
    found.length > 0 && h('div', {}, h('h2', {}, t('Found on this computer')), h('div', { cls: 'rows' }, found.map(p => row(p.name, icon('chevron'), () => openProgramPage(p.path, after), { id: p.path, ic: 'rocket', sub: p.link.opens || linkText(p.link) })))),
    h('div', {}, found.length > 0 && h('h2', {}, t('Not in the list?')), h('div', { cls: 'rows' }, row(t('Browse the computer'), icon('chevron'), () => pickFile({ title: () => t('Choose the program'), programs: true, extensions: programKinds(), done: path => openProgramPage(path, after) }), { id: 'browse', ic: 'folder' }))),
  ], { adding: true, actions: { lt: end(0), rt: end(-1) }, back: () => restore(list, true) });
  if (found.length) return;
  found = await look;
  if (!found.length || !layers.includes(list)) return;
  list.refresh();
  if (top() === list) document.activeElement.scrollIntoView({ block: 'nearest' });
};
const openProgramPage = async (first, after) => {
  const p = { program: '', target: '', args: '', given: '', name: '', about: null }, base = x => x.split(/[\\/]/).pop(), native = x => system === 'windows' ? x.replaceAll('/', '\\') : x;
  // A shortcut that opens nothing Oort NX can start is refused here, with its reason. Its own options come before the ones typed.
  const choose = async path => {
    try {
      p.about = await ask('programs.about', { path }); p.program = path;
      const typed = p.args === p.given ? '' : p.args;
      p.given = p.about?.args ?? ''; p.args = [p.given, typed].filter(Boolean).join(' ');
    } catch (e) { return because(e); }
  };
  const from = top(), refused = await choose(first);
  if (top() !== from) return;
  const add = async () => {
    try {
      const r = await ask('programs.add', { program: p.program, target: p.target || null, args: p.args, name: p.name });
      S.play('success'); showAll(); await reload(); selected = r.added;
      if (after) {
        while (top().adding) pop();
        homeLayer.redraw();
        return await after();
      }
      while (layers.length > 1 && !top().guide && !top().pending?.()) pop();
      if (top().guide) top().refresh(); else homeLayer.redraw();
    } catch (e) { deny(document.activeElement, because(e)); }
  };
  sheet(() => t('Add a program'), layer => h('div', { cls: 'rows' },
    row(t('Program'), p.program ? (p.about?.link && p.about.name) || base(p.program) : t('Choose'), () => pickFile({ title: () => t('Choose the program'), programs: true, extensions: programKinds(), done: async x => { const no = await choose(x); layer.refresh(); if (no) deny(document.activeElement, no); } }), { id: 'program', ic: 'terminal', sub: p.program && [p.about?.link ? linkText(p.about.link) : native(p.program), p.about?.publisher, p.about?.version && t('Version %@', p.about.version)].filter(Boolean).join(', ') }),
    // A game of Steam's keeps its own name and options.
    ...ofSteam(p.about?.link) ? [] : [row(t('Game file'), p.target ? base(p.target) : t('Optional'), () => pickFile({ title: () => t('Game file'), done: x => { p.target = x; layer.refresh(); } }), { id: 'target', ic: 'save', sub: p.target && native(p.target), help: t('For an emulator: the game it opens. Passed to the program as its last argument.') }),
    row(t('Arguments'), p.args || t('Optional'), () => type(t('Arguments'), p.args, x => { p.args = x; layer.refresh(); }), { id: 'args', ic: 'tune', help: t('Put quotes around an argument with spaces.') }),
    row(t('Name'), p.name || (!p.target && p.about?.name) || base(p.target || p.program).replace(/\.[^.]+$/, '') || t('Automatic'), () => type(t('Name'), p.name || p.about?.name || '', x => { p.name = x; layer.refresh(); }), { id: 'name', ic: 'edit' })],
    row(t('Add to the library'), icon('add'), add, { id: 'add', off: !p.program && t('Choose the program first.') })), { adding: true });
  if (refused) deny(document.activeElement, refused);
};
/* ---------- Playing ---------- */
let playing = null, preparing = null;
const play = async id => {
  const g = { ...(game(id) || await ask('game', { id })) };
  if (playing) return running(g) ? primary(g)[1]() : held();
  if (removing.is(id)) return deny(document.activeElement);
  S.play('play');
  dismissCard(); playing = g; g.phase = g.kind === 'steam' ? 'waiting' : null; openPlaying();
  try { await invoke('launch', { id, fullscreen: full }); } catch (e) {
    const left = !layers.some(l => l.launch);
    letGo(g); if (left) played();
    dialog(t('%@ did not start', g.name), because(e), [[t('Details'), () => openDetail(id)], [t('Close'), () => {}]]);
  }
};
/* Black, the game's name, its art: what the Mac app shows while a game starts. Coming back to Oort finds it here, and
   Back goes to the library, where the game can be gone back to or closed. */
const openPlaying = () => {
  const g = playing, layer = { el: h('section', { cls: 'launch', role: 'status', 'aria-label': t('Starting %@', g.name) }), launch: true };
  const draw = late => layer.el.replaceChildren(...[g.hero && h('div', { cls: 'bg', style: `background-image:url("${artURL(g, 'hero')}")` }), h('div', { cls: 'mid' }, g.logo ? h('img', { cls: 'logo', src: artURL(g, 'logo'), alt: g.name }) : [g.mark && !g.hero && h('img', { cls: 'mark', src: artURL(g, 'mark'), alt: '' }), h('h1', {}, g.name)], awaited(g) && h('p', { role: 'status' }, awaited(g)), late && h('div', { cls: 'keys' }, awaited(g) ? key(t('Cancel'), cancelGame, { id: 'close' }) : key(t('Close Game'), askClose, { id: 'close' })))].filter(Boolean));
  draw(false); layer.actions = { b: toLibrary }; layer.hints = () => [[['b', t('Library'), toLibrary]], layer.late ? [['a', t('Select')]] : []];
  layer.timer = setTimeout(() => { layer.late = true; draw(true); if (top() === layer) first(layer); hints(); }, 4000); layer.gone = () => clearTimeout(layer.timer);
  layer.played = () => { draw(layer.late); if (layer.late && top() === layer) first(layer); };
  push(layer);
};
/* The library, on the game that runs. A setting not saved yet stays on screen: the library is under it. */
const toLibrary = async () => {
  const g = playing;
  S.play('back'); invoke('stay').catch(() => {}); pop();
  while (layers.length > 1 && !top().pending?.()) pop();
  selected = g.id; await reload(false, g);
  if (playing !== g) return;
  selected = g.id; homeLayer.redraw(); if (top() === homeLayer) { homeLayer.keep = 'primary'; restore(homeLayer); }
};
/* What a game that is over takes with it: its launch screen and its question, never another layer. */
const letGo = g => { playing = null; endNote(); for (const l of layers.filter(l => l.launch || g && l.of === g).reverse()) drop(l); };
const played = () => { for (const l of layers) l.played?.(); };
const ended = async end => {
  const g = playing, name = end.name || g?.name || '', shown = g && game(g.id);
  letGo(g); await reload(false, shown); played();
  // The game ran, but its time could not be kept, or only up to its last sign of life: that is said, and no time.
  const code = end.uncounted || end.error === 'disk' && 'disk';
  const lost = code && [end.uncounted ? t('This session of %@ is not counted.', name) : t('The end of this session of %@ may not be counted.', name), code === 'disk' && because(code)];
  if (lost && !end.crashed) return dialog(t('Play time not saved'), lost, [[t('Close'), () => {}]]);
  if (end.cancelled) return S.play('back');
  S.play('resume');
  if (end.error === 'steam-not-started') return dialog(t('%@ did not start', name), because(end.error), [[t('Details'), () => openDetail(end.id)], [t('Close'), () => {}]]);
  // A game's own words for its exit code are its own: said as such, in its language.
  if (end.crashed || end.error) dialog(t('%@ stopped', name), [end.message ? t('The game says: “%@”', end.message) : end.error && !lost ? because(end.error) : t('It closed with an error. Its last messages are kept with Oort NX’s logs.'), lost].flat(), [[t('Details'), () => openDetail(end.id, 'inputs')], [t('Log'), openLogs], [t('Close'), () => {}]]);
  else if (V.sessionCard) card(h('strong', {}, end.name || ''), t('Session ended'), t('This session: %@', duration(end.seconds)), t('In total: %@', duration(end.total)));
};
let carded = 0;
const dismissCard = () => {
  clearTimeout(carded);
  $('#card').classList.remove('on');
  $('#card-status').textContent = '';
};
/* A sentence about what was just asked, where no help line shows it: as short-lived as there, gone with its screen. */
const note = text => { card(text); $('#card').classList.add('note'); clearTimeout(carded); carded = setTimeout(dismissCard, 6000); };
const endNote = () => { if ($('#card.on.note')) dismissCard(); };
const card = (...lines) => {
  const c = $('#card');
  c.classList.remove('note');
  clearTimeout(carded);
  c.replaceChildren(...lines.map(l => typeof l === 'string' ? h('span', {}, l) : l));
  $('#card-status').textContent = [...c.children].map(line => line.textContent).join(' ');
  c.classList.add('on');
  carded = setTimeout(dismissCard, 8000);
};
const prepare = async id => { try { await invoke('prepare', { id }); preparing = { id, value: 0, text: '' }; S.play('play'); top().refresh?.(); } catch (e) { deny(document.activeElement, because(e)); dialog(t('This game could not get ready'), because(e), [[t('Close'), () => {}]]); } };
const prepared = async p => {
  const layer = layers.find(l => l.id === p.id);
  if (p.progress) {
    preparing = { id: p.id, ...p.progress };
    const bar = layer && $('.bar', layer.el);
    if (bar) {
      bar.style.setProperty('--at', p.progress.value);
      bar.setAttribute('aria-valuenow', p.progress.value);
      const stage = $('.wait .say', layer.el);
      if (stage.textContent !== p.progress.text) stage.textContent = p.progress.text;
    }
    layers.find(l => l.activity)?.refresh();
    return;
  }
  preparing = null; await reload(); layer?.refresh?.(); if (!layer) homeLayer.redraw(); layers.find(l => l.activity)?.refresh();
  if (p.end.done) { S.play('success'); card(h('strong', {}, game(p.id)?.name || ''), t('Ready to play')); return; }
  // Cancelled by the player: nothing failed.
  if (p.end.cancelled) return S.play('back');
  const why = p.end.missing?.length ? t('Its setup step ended without making %@.', p.end.missing.join(', ')) : p.end.message ? t('The game says: “%@”', p.end.message)
    : p.end.error ? because(p.end.error) : t('Its setup step stopped with code %@.', p.end.code ?? '—');
  dialog(t('This game could not get ready'), why, [[t('Details'), () => openDetail(p.id, 'prepare')], [t('Log'), openLogs], [t('Close'), () => {}]]);
};

/* ---------- The first steps: short, never in the way, and there again in Settings ---------- */
const openGuide = async (at = 'welcome') => {
  // before: Steam's row of the games page as the core says it before it is read, while it is looked for and without an answer.
  const { pages, steam: before } = await ask('guide'), question = onlineQuestion;
  // steam: Steam's row of the games page, as the core decides it; take: what its switch shows, kept until the player goes on.
  let page = at, steam = null, take = null;
  const lookSteam = async () => { steam = null; take = null; steam = (await ask('integrations', { at: 'guide' }).catch(() => null))?.entries[0] ?? before.unanswered; take = steam.checked ?? null; };
  const layer = { el: h('section', { cls: 'veil guide' }), guide: true };
  const set = async (id, value) => { await ask('settings.set', { id, value }); const p = await ask('settings.save', { id }); apply(p.view); layer.refresh(); };
  const turn = async d => {
    const to = pages[pages.indexOf(page) + d];
    if (!to) return end();
    if (page === 'games' && d > 0 && take != null && (await ask('integrations.keep', { on: take })).rescan) await reload(true);
    page = to; S.play(d > 0 ? 'confirm' : 'back'); layer.keep = 'continue';
    await ask('guide', { page }).catch(() => {});
    if (page === 'games') { steam = null; enter(); await lookSteam(); }
    enter();
  };
  const enter = () => { if (!layers.includes(layer)) return; fill(layer.el, draw()); if (layer === top()) { layer.focus(layer); settle(); } };
  const end = async () => { await ask('guide', { done: true }).catch(() => {}); await reload(); S.play('success'); pop(); homeLayer.redraw(); };
  const online = async on => { await ask('online.set', { on }); if (on) await reload(); await turn(1); };
  const options = id => layer.settings?.categories.flatMap(c => [...c.rows, ...c.subjects.flatMap(x => x.rows)]).find(r => r.id === id);
  const pick = (id, ic) => { const r = options(id); return r && chooser(t(r.title), r.options.map(o => [o.value, optionText(id, o)]), r.value, v => set(id, v), { id, ic }); };
  const faces = {
    welcome: () => ({ title: t('Welcome to Oort NX'), say: t('The games you already have, in one library. No account is needed.'), rows: [pick('appLanguage', 'language')] }),
    controller: () => ({ title: t('Your controller'), say: t('Plug one in or pair it, then press any button. Keyboard and mouse work everywhere too.'), rows: [row(pad ? padName(pad.name) || t('Controller') : plugged[0] || t('No Gamepad Connected'), pad ? [t('Controller recognised'), dot('ok')] : plugged.length ? t('Press any button') : t('Keyboard and mouse are ready'), () => {}, { id: 'pad', ic: 'gamepad' }), pick('buttonNames', 'tune')] }),
    games: () => ({ title: t('Where are your games?'), say: t('Add what you want now, or later with the + tile. Nothing is moved or changed.'), rows: [
      entryRow(steam ? { ...steam, checked: take ?? undefined } : before.looking, null, { press: () => { if (take == null || take && held()) return; take = !take; S.play('confirm', document.activeElement); layer.refresh(); } }),
      ...gameSources.map(e => entryRow(e, null, { after: () => layer.refresh() })),
    ], status: L.total ? t('%lld games in your library', L.total) : null }),
    online: () => ({ title: wording(question.title), say: wording(question.text), rows: [], keys: [key(wording(question.no), () => online(false), { id: 'continue' }), key(wording(question.yes), () => online(true), { id: 'yes' })], status: t('You can change this in Settings, Integrations.') }),
    done: () => ({ title: t('All set'), say: t('%lld games in your library', L.total), rows: [], status: t('The + tile adds games. Settings has these steps again, under General.'), next: t('Open library') }),
  };
  const draw = () => {
    const f = faces[page](), last = page === 'welcome';
    return [h('div', { cls: 'steps', role: 'dialog', 'aria-label': f.title }, h('p', { cls: 'num count' }, `${pages.indexOf(page) + 1} / ${pages.length}`), h('h1', {}, f.title), h('p', { cls: 'lead' }, f.say), f.rows.filter(Boolean).length > 0 && h('div', { cls: 'list' }, h('div', { cls: 'rows' }, f.rows)), f.status && h('p', { cls: 'status', role: 'status' }, f.status),
      h('div', { cls: 'keys' }, f.keys || key(f.next || t('Continue'), () => turn(1), { id: 'continue' }), last ? key(t('Skip setup'), end, { id: 'skip' }) : key(t('Back'), () => turn(-1), { id: 'back' })))];
  };
  layer.focus = l => $('[data-id=continue]', l.el)?.focus({ preventScroll: true });
  layer.refresh = async () => { layer.settings = await ask('settings'); if (layers.includes(layer)) again(layer, draw); };
  layer.redraw = layer.refresh; layer.back = () => layer.refresh(); layer.padChanged = () => layer.refresh();
  layer.move = (dir, a) => {
    if (dir === 'left' || dir === 'right') { if (!a.classList.contains('row')) return false; if (a.step) a.step(dir === 'left' ? -1 : 1); else S.play('deny', a); return true; }
    // The rows, then the key that goes on: the same way down and up.
    const list = [...layer.el.querySelectorAll('.row')], i = list.indexOf(a), n = i < 0 ? dir === 'up' && list.at(-1) : list[i + (dir === 'up' ? -1 : 1)] || dir === 'down' && $('[data-id=continue]', layer.el);
    if (n) go(n); else S.play('deny', a);
    return true;
  };
  layer.actions = { b: () => page === 'welcome' ? null : turn(-1) };
  layer.hints = () => [[page !== 'welcome' && ['b', t('Back'), () => turn(-1)]], [aHint()]];
  layer.settings = await ask('settings');
  if (page === 'games') await lookSteam();
  layer.el.append(...shown([draw()]));
  S.play('open'); push(layer);
};

/* ---------- Start ---------- */
export const oort = { act, ask, hand, live, dropped, apply, layers, sounds: S, cloud: C, get view() { return V; }, get library() { return L; }, guide: openGuide, pad: s => padding.feed(s), fullscreen: setFullscreen };
const start = async () => {
  const hello = await ask('hello', { languages: [...navigator.languages] });
  prompts = await ask('prompts'); plugged = await invoke('pads'); abilities = await invoke('abilities').catch(() => ['quit']); version = hello.version; system = hello.system; onlineQuestion = hello.onlineQuestion; gameSources = hello.gameSources; TABS = hello.tabs; full = hello.view.fullscreen; home = hello.lastHome === 'collection' ? 'collection' : 'spotlight';
  apply(hello.view); tab = TABS.includes(hello.view.startingTab) ? hello.view.startingTab : TABS[0]; gamesShown = hello.view.played;
  if (hello.view.restore && hello.lastGame) selected = hello.lastGame;
  await reload();
  homeLayer.el.classList.add('layer'); layers.push(homeLayer); host.append(homeLayer.el); homeLayer.redraw();
  T.event.listen('tauri://drag-drop', e => dropped(e.payload?.paths)); T.event.listen('session', e => ended(e.payload)); T.event.listen('prepare', e => prepared(e.payload)); T.event.listen('online', e => found(e.payload)); T.event.listen('steam', e => { if (playing?.id === e.payload.id) { playing.phase = e.payload.phase; played(); } }); T.event.listen('pad', e => padding.feed(e.payload)); T.event.listen('pads', e => { plugged = e.payload; padChanged(); top()?.padChanged?.(); });
  // Games unzipped while Oort was behind show on return.
  addEventListener('focus', async () => {
    if (playing) return;
    // Back from copying a game's files or moving its program: its page says what is true now.
    if (layers.length > 1) { const l = top(); if (l.id && l.refresh && !l.over) l.refresh().catch(() => {}); return; }
    const before = JSON.stringify(L.games.map(g => [g.id, g.state])); await reload(true); if (JSON.stringify(L.games.map(g => [g.id, g.state])) !== before) homeLayer.redraw();
  });
  S.warm(); S.play('boot');
  if (hello.guide.open) await openGuide(hello.guide.page);
  else if (hello.guide.news) { await ask('guide', { seen: true }); dialog(t('What’s new in Oort NX'), t('The + button (Menu, Options) now opens the options of the chosen game, and Home or + held opens the control center: your library, Settings, full screen, Quit. With a mouse: the wheel, and a right click for the options.'), [[t('Open library'), () => {}], [t('Controls'), () => openControls()]], { long: true }); }
  root.dataset.ready = '1'; root.dataset.version = version;
  window.oort = oort;
};
/* Oort could not start: a sentence in the system's language, and the three ways out, by controller, keyboard or mouse. */
const failed = e => {
  console.warn('oort: start', e);
  if (!V.language) root.lang = language = languageFor(navigator.languages, Object.keys(STRINGS));
  const open = String(e) === 'already-open', layer = { el: h('section'), actions: { b: () => {} } };
  layer.el.append(h('div', { cls: 'empty' }, h('h1', {}, open ? t('Oort NX is already open') : t('Oort NX could not start')), h('p', { cls: 'say' }, String(e).startsWith('core-') || open ? because(String(e).split(':')[0]) : t('That did not work. Try again.')),
    h('div', { cls: 'keys' }, key(t('Try again'), () => open ? invoke('restart').catch(() => {}) : location.reload(), { id: 'again' }), !open && key(t('Logs'), openLogs, { id: 'logs' }), key(t('Quit'), quit, { id: 'quit' }))));
  layers.splice(0); host.replaceChildren(); layer.el.classList.add('layer'); layers.push(layer); host.append(layer.el); first(layer); hints();
  root.dataset.ready = 'error';
};
start().catch(failed);
