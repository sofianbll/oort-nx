// node --test apps/pc/tests/nav.test.mjs : what needs no window.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import vm from 'node:vm';
globalThis.matchMedia = () => ({ matches: false, addEventListener() {} });
const { nearest, repeater, brand, readPad, padName, reader } = await import('../ui/gen/nav.js');
const { handOf, stepper, swiper } = await import('../ui/gen/input.js');
const { menuOf } = await import('../ui/menu.js');
const { arrange } = await import('../ui/answers.js');
const { KINDS, SHAPES, padKind, kindNames, pressed, liveOf, sides, crosses } = await import('../ui/pads.js');
const { STRINGS, GAME_WORDS } = await import('../ui/gen/strings.js');
const { gameWord } = await import('../ui/gen/words.js');
const { translate, screenWords } = await import('../ui/gen/screen.js');
const { languageFor } = await import('../ui/language.js');
const box = (left, top, width = 100, height = 40) => ({ getBoundingClientRect: () => ({ left, top, width, height, right: left + width, bottom: top + height }) });

test('the nearest element is the one a hand expects', () => {
  const a = box(0, 0), right = box(120, 0), far = box(300, 0), below = box(0, 60), diagonal = box(140, 60), list = [a, right, far, below, diagonal];
  assert.equal(nearest(a, list, 'right'), right);
  assert.equal(nearest(right, list, 'right'), far);
  assert.equal(nearest(a, list, 'down'), below);
  assert.equal(nearest(right, list, 'down'), diagonal);
  assert.equal(nearest(a, list, 'up'), null);
  assert.equal(nearest(below, list, 'up'), a);
});
test('a held direction fires, waits, then repeats', () => {
  const out = [], turn = repeater(d => out.push(d), 340, 110);
  for (let now = 0; now <= 600; now += 10) turn('down', now);
  assert.equal(out.length, 4);
  turn(null, 610); turn('down', 620); turn('up', 630);
  assert.deepEqual(out.slice(4), ['down', 'up']);
});
test('controllers are told apart', () => {
  assert.equal(brand('Pro Controller (STANDARD GAMEPAD Vendor: 057e Product: 2009)'), 'nintendo');
  assert.equal(brand('DualSense Wireless Controller (Vendor: 054c)'), 'playstation');
  assert.equal(brand('Xbox Wireless Controller'), 'xbox');
  assert.equal(brand('8BitDo'), 'xbox');
});
test('standard and raw controllers read the same', () => {
  const buttons = n => Array.from({ length: n }, () => ({ pressed: false, value: 0 }));
  const std = { id: 'x', mapping: 'standard', buttons: buttons(17), axes: [0, 0, 0, 0] };
  std.buttons[13].pressed = true; std.buttons[7].value = .9;
  let r = readPad(std);
  assert.ok(r.b.down && r.b.r2 && !r.b.up);
  const raw = { id: '057e-2009-Pro Controller', mapping: '', buttons: buttons(14), axes: [0, 0, 0, 0, 0, 0, 0, 0, 0, .1429] };
  r = readPad(raw);
  assert.ok(r.b.down && !r.b.up && !r.b.left);
  raw.axes[9] = 1.28; assert.ok(!readPad(raw).b.down);
});
const idle = { s: false, e: false, w: false, n: false, l1: false, r1: false, l2: false, r2: false, minus: false, plus: false, l: false, r: false, h: false, up: false, down: false, left: false, right: false };
const playing = (name = 'Xbox Controller', more = {}) => {
  const out = []; let now = 0;
  const read = reader({ act: x => out.push(x), hold: x => out.push('hold ' + x), found: p => out.push(p ? 'found ' + p.brand + (p.pressed ? ' pressed' : '') : 'gone'), scroll: () => {}, live: () => {}, ...more });
  return { out, step: (b = {}, ms = 16, ax = [0, 0, 0, 0]) => { now += ms; read(b === null ? null : { name, b: { ...idle, ...b }, ax }, now); return out.splice(0); } };
};
test('+, Home and − act when let go, and hold for something else', () => {
  for (const [key, role] of [['plus', 'menu'], ['h', 'home'], ['minus', 'view']]) {
    const p = playing(); p.step();
    assert.deepEqual(p.step({ [key]: true }), [], key + ' waits to be let go');
    assert.deepEqual(p.step({}), [role]);
    p.step({ [key]: true }); assert.deepEqual(p.step({ [key]: true }, 500), ['hold ' + role]); assert.deepEqual(p.step({}), [], 'a hold is not a press too');
  }
});
test('X acts at once, and waits to be let go only while holding it means something', () => {
  for (const [name, x] of [['Xbox Controller', 'w'], ['Pro Controller (Vendor: 057e)', 'n']]) {
    const plain = playing(name); plain.step(); assert.deepEqual(plain.step({ [x]: true }), ['x']); assert.deepEqual(plain.step({ [x]: true }, 500), []); assert.deepEqual(plain.step({}), []);
    let holds = true; const p = playing(name, { holdsX: () => holds }); p.step();
    assert.deepEqual(p.step({ [x]: true }), []); assert.deepEqual(p.step({}), ['x'], 'a short press is still X');
    p.step({ [x]: true }); assert.deepEqual(p.step({ [x]: true }, 500), ['hold x']); assert.deepEqual(p.step({}), []);
    p.step({ [x]: true }); p.step(null); assert.deepEqual(p.step({}), [], 'not one the window lost');
    holds = false; assert.deepEqual(p.step({ [x]: true }), ['x']); assert.deepEqual(p.step({}), []);
  }
});
test('a button held as the window goes behind does nothing on return', () => {
  const p = playing(); p.step(); p.step({ plus: true }); p.step(null); assert.deepEqual(p.step({}).filter(x => x === 'menu'), []);
});
test('what a controller does at once, by its family', () => {
  const xbox = playing(); xbox.step(); assert.deepEqual(xbox.step({ s: true }), ['a']); assert.deepEqual(xbox.step({ n: true }), ['y']);
  const pro = playing('Pro Controller (Vendor: 057e)'); pro.step(); assert.deepEqual(pro.step({ e: true }), ['a']); assert.deepEqual(pro.step({ w: true }), ['y']);
});
test('a controller found by a press says so; a stick that leans a little does not', () => {
  assert.deepEqual(playing().step({ s: true }), ['found xbox pressed']);
  assert.deepEqual(playing().step({}, 16, [.2, 0, 0, 0]), ['found xbox']);
});
test('the touchpad of a DualSense is its view button as Create is', () => {
  const g = { id: 'DualSense Wireless Controller (STANDARD GAMEPAD Vendor: 054c Product: 0ce6)', mapping: 'standard', buttons: Array.from({ length: 18 }, () => ({ pressed: false, value: 0 })), axes: [0, 0, 0, 0] };
  assert.ok(!readPad(g).b.minus); g.buttons[17].pressed = true; assert.ok(readPad(g).b.minus);
});
test('the last thing used is the one in hand, and a small knock is not', () => {
  const out = [], hand = handOf(h => out.push(h));
  assert.equal(hand.now, 'keys');
  hand.pad(); hand.pad(); assert.deepEqual(out, ['pad']);
  hand.move({ pointerType: 'mouse', movementX: 2, movementY: 1, timeStamp: 10 }); assert.equal(hand.now, 'pad', 'a small knock on the mouse');
  hand.move({ pointerType: 'mouse', movementX: 2, movementY: 1, timeStamp: 900 }); hand.move({ pointerType: 'mouse', movementX: 3, movementY: 0, timeStamp: 1900 }); assert.equal(hand.now, 'pad', 'small knocks far apart do not add up');
  for (let i = 0; i < 5; i++) hand.move({ pointerType: 'mouse', movementX: 4, movementY: 0, timeStamp: 3000 + i * 16 });
  assert.equal(hand.now, 'mouse');
  hand.move({ pointerType: 'mouse', movementX: 0, movementY: 0, timeStamp: 4000 }); hand.keys(); assert.equal(hand.now, 'keys');
  hand.down({ pointerType: 'touch' }); assert.equal(hand.now, 'touch'); hand.down({ pointerType: 'mouse' }); assert.equal(hand.now, 'mouse');
  let later; hand.keys(); hand.lifted({ pointerType: 'touch' }, f => { later = f; }); assert.equal(hand.now, 'keys', 'a press changes nothing while it lasts'); later(); assert.equal(hand.now, 'touch');
  hand.lifted({ pointerType: 'mouse' }, f => { later = f; }); hand.pad(); later(); assert.equal(hand.now, 'pad', 'what came since has the last word');
});
test('a notch of a wheel is one game, a touchpad adds up', () => {
  const out = [], wheel = stepper(d => out.push(d));
  const turn = (deltaX, deltaY, timeStamp, deltaMode = 0) => wheel({ deltaX, deltaY, deltaMode, timeStamp });
  turn(0, 100, 0); turn(0, 100, 100); assert.deepEqual(out.splice(0), [1, 1]); turn(0, -120, 200); assert.deepEqual(out.splice(0), [-1]);
  turn(0, 3, 600, 1); assert.deepEqual(out.splice(0), [1], 'three lines');
  for (let i = 0; i < 20; i++) turn(10, 1, 1000 + i * 8); assert.equal(out.splice(0).length, 2, '200 points, 80 a game');
  turn(40, 0, 3000); turn(-45, 0, 3010); assert.deepEqual(out.splice(0), [], 'the other way starts again');
  turn(60, 0, 5000); turn(60, 0, 6000); assert.deepEqual(out.splice(0), [], 'and so does a pause');
});
test('a finger moves the shelf with it, and a tap stays a tap', () => {
  const out = [], s = swiper(d => out.push(d), () => 100);
  s.down(500, 1); s.move(496, 1); assert.equal(s.up(1), false); assert.deepEqual(out, []);
  s.down(500, 1); s.move(380, 1); s.move(290, 1); assert.deepEqual(out.splice(0), [1, 1]); s.move(405, 1); assert.deepEqual(out.splice(0), [-1]); assert.equal(s.up(1), true);
  s.down(500, 1); s.move(100, 2); assert.deepEqual(out, [], 'another finger'); s.up(1); s.move(0, 1); assert.deepEqual(out, [], 'and nothing once lifted');
});
test('the menu: five icons at most, Power in the middle, Quit last, nothing that does nothing', () => {
  const all = menuOf({ people: 2, abilities: ['fullscreen', 'hide', 'restart', 'quit'] });
  assert.deepEqual(all.map(x => x.id), ['profile', 'library', 'power', 'activity', 'settings']);
  assert.equal(all[2].id, 'power');
  for (const x of all) { assert.ok((x.entries || []).length <= 5, x.id); if (x.entries) assert.ok(x.entries.length > 0, x.id); }
  const power = all[2].entries.map(x => x.id); assert.deepEqual(power, ['fullscreen', 'hide', 'restart', 'quit']);
  assert.deepEqual(menuOf({ people: 1, abilities: ['restart', 'quit'] })[2].entries.map(x => x.id), ['restart', 'quit']);
  assert.ok(!menuOf({ people: 1, abilities: ['quit'] })[0].entries.some(x => x.id === 'switch'), 'one profile: nobody to switch to');
  const nobody = menuOf({ people: 0, abilities: ['quit'] }); assert.deepEqual(nobody.map(x => x.id), ['controllers', 'library', 'power', 'activity', 'settings'], 'without a profile, Controllers is in its place'); assert.ok(!nobody[0].entries, 'and opens at once');
  assert.ok(!menuOf({ people: 1, abilities: [] }).some(x => x.id === 'power'), 'no power a host does not have');
});
test('the answers of a question stand as the Mac’s: a row up to three, a column from four', () => {
  const said = (...names) => { const { column, groups } = arrange(names.map(name => ({ name, danger: name.startsWith('!') }))); return [column, ...groups.map(g => g.map(a => a.name).join(' '))]; };
  assert.deepEqual(said('Close'), [false, 'Close']);
  assert.deepEqual(said('Quit', 'Cancel'), [false, 'Cancel', 'Quit']);
  assert.deepEqual(said('!Remove', 'Cancel'), [false, 'Cancel', '!Remove']);
  assert.deepEqual(said('Details', 'Log', 'Close'), [false, 'Close', 'Log Details']);
  assert.deepEqual(said('Save', '!Leave', 'Keep'), [false, '!Leave', 'Keep Save']);
  assert.deepEqual(said('Use', '!Delete', 'Other', 'Cancel'), [true, 'Use Other !Delete Cancel']);
});
test('each kind of controller is told, named and drawn', () => {
  for (const [name, kind] of [['Xbox Wireless Controller', 'xbox'], ['8BitDo Ultimate', 'xbox'], ['DualSense Wireless Controller (Vendor: 054c)', 'playstation'], ['Pro Controller (STANDARD GAMEPAD Vendor: 057e Product: 2009)', 'switchPro'], ['Nintendo Switch Pro Controller', 'switchPro'], ['Joy-Con (L) (STANDARD GAMEPAD Vendor: 057e Product: 2006)', 'joyConLeft'], ['Joy-Con (R) (Vendor: 057e Product: 2007)', 'joyConRight'], ['Joy-Con L+R (STANDARD GAMEPAD Vendor: 057e Product: 200e)', 'joyConPair'], [undefined, 'xbox']]) assert.equal(padKind(name), kind, name);
  for (const kind of KINDS) {
    const s = SHAPES(kind);
    assert.ok(s.body.length > 300, `${kind}: ${s.body.length} dots`); assert.ok(s.rim.length >= 150, kind);
    for (const [x, y] of [...s.body, ...s.rim]) assert.ok(Math.abs(x) <= 1 && y > -.8 && y < .75, `${kind}: inside the drawing`);
    for (const button of ['a', 'b', 'x', 'y']) assert.ok(s.anchors[button], `${kind} has ${button}`);
    assert.ok(['xbox', 'playstation', 'nintendo'].includes(kindNames(kind)));
  }
  // The dots leave the buttons clear.
  const a = SHAPES('xbox').parts.find(p => p.button === 'a'); assert.ok(!SHAPES('xbox').body.some(([x, y]) => Math.hypot(x - a.x, y - a.y) < a.radius));
});
test('a pressed button lights the one drawn, whatever the family', () => {
  assert.deepEqual([...pressed({ name: 'Xbox', b: { ...idle, s: true, plus: true, l2: true } })].sort(), ['a', 'menu', 'zl']);
  assert.deepEqual([...pressed({ name: 'Pro Controller 057e', b: { ...idle, s: true, l: true } })].sort(), ['b', 'l3']);
  let now = 0, woke = 0; const live = liveOf(() => now); live.listen(() => woke++);
  live.feed({ name: 'Xbox', b: { ...idle, s: true }, ax: [.5, 0, 0, 0] }); assert.equal(live.light('a'), 1); assert.equal(live.left[0], .5); assert.ok(woke > 0 && live.awake());
  live.feed({ name: 'Xbox', b: idle, ax: [0, 0, 0, 0] }); now = 180; assert.ok(live.light('a') > .4 && live.light('a') < .6, 'it fades'); now = 1000; assert.equal(live.light('a'), 0); assert.ok(!live.awake());
  const before = woke; live.feed({ name: 'Xbox', b: idle, ax: [0, 0, 0, 0] }); assert.equal(woke, before, 'a pad at rest wakes nothing');
  live.feed(null); assert.equal(live.held.size, 0);
});
test('no two lines of the button map cross', () => {
  const buttons = ['up', 'a', 'b', 'x', 'y', 'l', 'r', 'zl', 'zr', 'l3', 'r3', 'view', 'menu', 'home'];
  for (const kind of KINDS) {
    const s = SHAPES(kind), [left, right] = sides(buttons, s, 46 / 230);
    assert.equal(left.length + right.length, buttons.filter(b => s.anchors[b]).length, kind);
    for (const [list, edge] of [[left, -1.15], [right, 1.15]]) {
      const at = i => [edge, (i - (list.length - 1) / 2) * 46 / 230 - .05];
      for (let i = 0; i < list.length; i++) for (let k = i + 1; k < list.length; k++) assert.ok(!crosses(s.anchors[list[i]].middle, at(i), s.anchors[list[k]].middle, at(k)), `${kind}: ${list[i]} and ${list[k]}`);
    }
  }
});
test('the state sent by the host has the same buttons', () => {
  const rust = readFileSync(new URL('../src-tauri/src/pad.rs', import.meta.url), 'utf8');
  const names = [...rust.matchAll(/Button::\w+, "(\w+)"/g)].map(m => m[1]).sort();
  const b = readPad({ id: 'x', mapping: 'standard', buttons: Array.from({ length: 17 }, () => ({})), axes: [0, 0, 0, 0] }).b;
  assert.deepEqual(names, Object.keys(b).sort());
});
test('every text has its seven languages, with the same holes', () => {
  const holes = s => (String(typeof s === 'object' ? s.other : s).match(/%(?:\d+\$)?(?:lld|@|d)/g) || []).length;
  assert.deepEqual(Object.keys(STRINGS).sort(), ['de', 'en', 'es', 'fr', 'it', 'pt-BR', 'zh-Hans']);
  for (const [language, texts] of Object.entries(STRINGS)) {
    assert.deepEqual(Object.keys(texts), Object.keys(STRINGS.en), language);
    for (const [key, en] of Object.entries(STRINGS.en)) assert.equal(holes(texts[key]), holes(en), `${language}: ${key}`);
  }
});
test('without the core, the page picks the language the core would', () => {
  // CompanionTests.swift reads the same cases.
  for (const { preferred, language } of JSON.parse(readFileSync(new URL('./languages.json', import.meta.url), 'utf8')))
    assert.equal(languageFor(preferred, Object.keys(STRINGS)), language, JSON.stringify(preferred));
});
test('numbers and plurals follow the language', () => {
  const games = (language, n) => translate(STRINGS, language, '%lld games in your library', n);
  assert.equal(games('en', 1), '1 game in your library');
  assert.equal(games('en', 12345), '12,345 games in your library');
  assert.match(games('de', 12345), /^12\.345 /);
  assert.match(games('fr', 12345), /^12\u202f345 /);
  for (const [language, form] of [['fr', 'one'], ['pt-BR', 'one'], ['de', 'other'], ['es', 'other'], ['it', 'other'], ['zh-Hans', 'other']])
    assert.equal(games(language, 0), STRINGS[language]['%lld games in your library'][form].replace('%lld', '0'), language);
  assert.equal(translate({ en: {} }, 'de', 'Code %@', 12345), 'Code 12345', 'a code or a year is no quantity');
});
test('the words follow the order of each language', () => {
  const say = (value, ...args) => translate({ en: { key: value } }, 'en', 'key', ...args);
  assert.equal(say('%@ into %@', 'a.iso', 'Games'), 'a.iso into Games', 'without a number, in turn');
  assert.equal(say('Into %2$@, %1$@', 'a.iso', 'Games'), 'Into Games, a.iso');
  assert.equal(say('%1$@ and %2$@: %1$@ first', 'One', 'Two'), 'One and Two: One first', 'a value said twice');
  const plural = { one: '%2$@: %1$lld game', other: '%2$@: %1$lld games' };
  assert.equal(say(plural, 1, 'Coast'), 'Coast: 1 game');
  assert.equal(say(plural, 1234, 'Coast'), 'Coast: 1,234 games');
  assert.equal(say('%1$@ by %2$@ now', '', 'Two'), 'by Two now');
  assert.equal(say('One %@ two', ''), 'One two', 'an empty value leaves no double space');
  assert.equal(say('%2$@ stopped', 'One'), 'stopped', 'a value that is not there');
  // The shared screens say their texts with the same function.
  const t = (key, ...args) => translate({ en: { key: '%2$@ of %1$@' } }, 'en', key, ...args);
  assert.equal(screenWords({ key: 'key', args: ['Steam', '3'] }, t, 'en'), '3 of Steam');
});
test('the previous tab and the way back are two words', () => {
  for (const [language, texts] of Object.entries(STRINGS)) assert.notEqual(texts['Previous tab'], texts.Back, language);
  assert.equal(STRINGS.de['Previous tab'], 'Vorige Rubrik');
});
test('the page loads nothing from outside and holds no colour of its own', () => {
  const ui = new URL('../ui/', import.meta.url);
  for (const f of readdirSync(ui).filter(f => /\.(js|css|html)$/.test(f))) {
    const text = readFileSync(new URL(f, ui), 'utf8');
    assert.ok(!/(?:src|href|url\(|import\s+.*from)\s*=?\s*['"(]https?:/.test(text), f + ' loads from outside');
    assert.ok(!/innerHTML|insertAdjacentHTML|document\.write|eval\(/.test(text), f + ' writes markup from text');
  }
  const css = readFileSync(new URL('app.css', ui), 'utf8');
  const literal = [...css.matchAll(/#[0-9a-f]{3,8}\b/gi)].map(m => m[0].toLowerCase()).filter(c => !['#000', '#fff'].includes(c) && !/^#(cloud|art|hints|card)/.test(c) && !'#layers'.startsWith(c));
  assert.deepEqual(literal.filter(c => !['#ca', '#card'].includes(c)), []);
});
test('a controller is named as a player would', () => {
  assert.equal(padName('Xbox 360 Controller (XInput STANDARD GAMEPAD)'), 'Xbox 360 Controller');
  assert.equal(padName('Pro Controller (STANDARD GAMEPAD Vendor: 057e Product: 2009)'), 'Pro Controller');
  assert.equal(padName('Pad (left hand) (Vendor: 1234 Product: 5678)'), 'Pad (left hand)');
});
test('names games give their settings read in French when they are known', () => {
  const fr = text => gameWord(GAME_WORDS.fr, text);
  assert.equal(fr('Picture'), 'Image');
  for (const same of ['V-Sync', 'VSync', 'v-sync', 'Vertical Sync']) assert.equal(fr(same), 'Synchronisation verticale', same);
  assert.equal(fr('Coin magnet'), 'Coin magnet', 'an unknown name stays');
  assert.equal(fr('constructor'), 'constructor');
  assert.equal(gameWord(GAME_WORDS.en, 'Picture'), 'Picture');
});

test('French speaks to one player, as the rest of Oort', () => {
  const page = readdirSync(new URL('../ui/', import.meta.url)).filter(f => f.endsWith('.js')).map(f => readFileSync(new URL('../ui/' + f, import.meta.url), 'utf8')).join('\n');
  const used = [...page.matchAll(/\bt\((['"])((?:(?!\1)[^\\]|\\.)+)\1/g)].map(m => m[2].replace(/\\'/g, "'"));
  const own = Object.keys(STRINGS.fr);
  for (const key of [...used, ...own]) for (const text of [STRINGS.fr[key]].flatMap(v => typeof v === 'object' ? Object.values(v) : [v])) assert.ok(!/\b(vous|votre|vos)\b|(^|[\s(])(?!assez\b|chez\b)[A-Za-zéèê]+ez\b/i.test(text ?? ''), `${key}: ${text}`);
});

// Without a message the player gets "That did not work" for a refusal the host named.
test('every code the host answers has its sentence, in French too', () => {
  const rust = f => readFileSync(new URL('../src-tauri/src/' + f, import.meta.url), 'utf8').split(/#\[cfg\((?:all\()?test\b/)[0];
  const codes = new Set([...(rust('lib.rs') + rust('companion.rs')).matchAll(/"((?:core|already)-[a-z]+|start(?:-[a-z]+)?|program-missing)"/g)].map(m => m[1]));
  for (const code of ['core-start', 'core-lost', 'core-reply', 'already-open', 'already-preparing', 'already-playing', 'start', 'start-denied', 'start-elevation', 'program-missing']) assert.ok(codes.has(code), `${code} is still sent by the host`);
  const app = readFileSync(new URL('../ui/app.js', import.meta.url), 'utf8');
  const table = app.slice(app.indexOf('const reasons = {'), app.indexOf('/* A code the page does not know'));
  const says = new Map([...table.matchAll(/'?([a-z-]+)'?: \(\) => t\('((?:[^'\\]|\\.)*)'\)/g)].map(m => [m[1], m[2].replace(/\\'/g, "'")]));
  for (const code of codes) {
    assert.ok(says.has(code), `${code} has a sentence on the page`);
    assert.ok(says.get(code) in STRINGS.fr, `${code} has its French`);
  }
});

// The folder of the previous identifier is the only one the uninstaller may remove, never during an update.
test('the Windows uninstaller deletes the previous data folders only when asked and never in an update', () => {
  const hooks = readFileSync(new URL('../src-tauri/windows/hooks.nsh', import.meta.url), 'utf8').replace(/\r\n/g, '\n');
  const body = /!macro NSIS_HOOK_POSTUNINSTALL\n([\s\S]*?)!macroend/.exec(hooks)[1];
  const guarded = /\$\{If\} \$DeleteAppDataCheckboxState = 1\n\s*\$\{AndIf\} \$UpdateMode <> 1\n([\s\S]*?)\$\{EndIf\}/.exec(body);
  assert.ok(guarded, 'the case is ticked and it is not an update');
  const previous = /PREVIOUS_IDENTIFIER: &str = "([^"]+)"/.exec(readFileSync(new URL('../src-tauri/src/lib.rs', import.meta.url), 'utf8'))[1];
  const current = JSON.parse(readFileSync(new URL('../src-tauri/tauri.conf.json', import.meta.url), 'utf8')).identifier;
  assert.notEqual(previous, current);
  const removed = [...guarded[1].matchAll(/RmDir \/r "([^"]+)"/g)].map(m => m[1]);
  assert.deepEqual(removed, [`$LOCALAPPDATA\\${previous}`, `$APPDATA\\${previous}`], 'both copies, nothing else');
  assert.ok(guarded[1].indexOf('SetShellVarContext current') < guarded[1].indexOf('RmDir'), "the player's own folders, not the machine's");
  assert.ok(!body.replace(guarded[0], '').includes('RmDir'), 'nothing is removed outside the guard');
});

test('a Steam session counts the game, to the look, and never the wait before it', () => {
  // steam.js's own check, read without a window (its probe does not run here).
  const page = { probe() {} };
  vm.runInNewContext(readFileSync(new URL('./steam.js', import.meta.url), 'utf8'), page);
  const at = Date.parse, game = (pid, created, left) => `${created} game pid=${pid} created=${created} main=${created}\n${left} game pid=${pid} leaving\n`;
  // Three first sessions measured on CI runners (run 47379375027): x64, then ARM64 with the game slow to start, then fast.
  const earlier = game(1, '2026-12-04T17:00:00.0000000Z', '2026-12-04T17:00:05.0000000Z');
  const runs = [
    { asked: '2026-12-04T17:10:36.038Z', playing: '2026-12-04T17:10:38.174Z', seconds: 4,
      trace: earlier + game(6952, '2026-12-04T17:10:37.3481917Z', '2026-12-04T17:10:42.6751860Z') },
    { asked: '2026-12-04T17:11:24.655Z', playing: '2026-12-04T17:11:32.105Z', seconds: 26,
      trace: earlier + game(9332, '2026-12-04T17:11:31.8173615Z', '2026-12-04T17:11:58.3642599Z') },
    { asked: '2026-12-04T17:22:36.954Z', playing: '2026-12-04T17:22:39.390Z', seconds: 6,
      trace: earlier + game(1192, '2026-12-04T17:22:38.9906424Z', '2026-12-04T17:22:45.4632813Z') },
  ];
  for (const r of runs) {
    assert.equal(page.playTime(r.trace, at(r.asked), at(r.playing), r.seconds).ok, true, r.asked);
    // Counted from the request instead, as if the wait were play time: refused.
    const left = at(/(\S+) game pid=\d+ leaving\n$/.exec(r.trace)[1]);
    assert.equal(page.playTime(r.trace, at(r.asked), at(r.playing), Math.round((left - at(r.asked)) / 1000)).ok, false, r.asked);
    // Playing said before the game existed, or a second more than it lived: refused.
    assert.equal(page.playTime(r.trace, at(r.asked), at(r.asked), r.seconds).ok, false, r.asked);
    assert.equal(page.playTime(r.trace, at(r.asked), at(r.playing), Math.ceil((left - at(r.playing)) / 1000) + 2).ok, false, r.asked);
  }
  // The old bounds (3 to 9 s) refused the slow start the game itself took; the life it lived is what counts.
  assert.deepEqual({ ...page.playTime(runs[1].trace, at(runs[1].asked), at(runs[1].playing), 26) }, { ok: true, seconds: 26, life: 26.5, wait: 7.2 });
  assert.equal(page.playTime(earlier, at(runs[0].asked), at(runs[0].playing), 4).ok, false, 'no game after the request');
  // The second session (Glass Orchard, another drive) reads the same trace, after the first game: the game it compares
  // is the one created after its own request. Times from run 47379375027 (ARM64): Steam asked at 17:12:08.66, the game
  // lived 17:12:09.695 to 17:12:14.967, Oort counted 4 s; the request and « playing » are put just before and after.
  const both = runs[1].trace + game(12076, '2026-12-04T17:12:09.6954290Z', '2026-12-04T17:12:14.9667721Z');
  const again = { asked: at('2026-12-04T17:12:07.600Z'), playing: at('2026-12-04T17:12:10.200Z') };
  assert.deepEqual({ ...page.playTime(both, again.asked, again.playing, 4) }, { ok: true, seconds: 4, life: 5.3, wait: 2.1 });
  // Counted from the request, or more than the game lived: refused, as for the first session.
  assert.equal(page.playTime(both, again.asked, again.playing, Math.round((at('2026-12-04T17:12:14.9667721Z') - again.asked) / 1000)).ok, false, 'second session from the request');
  assert.equal(page.playTime(both, again.asked, again.playing, 7).ok, false, 'second session longer than its game');
  // Its request taken before the first game: the first game (26.5 s) is compared instead, and 4 s is refused.
  assert.equal(page.playTime(both, at(runs[1].asked), again.playing, 4).ok, false, 'the game after this request, not an earlier one');
});
