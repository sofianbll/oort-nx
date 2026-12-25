// node --test apps/pc/tests/nav.test.mjs : what needs no window.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import vm from 'node:vm';
globalThis.matchMedia = () => ({ matches: false, addEventListener() {} });
const { nearest, repeater, brand, readPad, padName, reader } = await import('../ui/gen/nav.js');
const { handOf, stepper, swiper } = await import('../ui/gen/input.js');
const { menuOf } = await import('../ui/menu.js');
const { KINDS, SHAPES, padKind, kindNames, pressed, liveOf, sides, crosses } = await import('../ui/pads.js');
const { STRINGS, GAME_WORDS } = await import('../ui/gen/strings.js');
const { gameWord } = await import('../ui/gen/words.js');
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
const playing = (name = 'Xbox Controller') => {
  const out = []; let now = 0;
  const read = reader({ act: x => out.push(x), hold: x => out.push('hold ' + x), found: p => out.push(p ? 'found ' + p.brand + (p.pressed ? ' pressed' : '') : 'gone'), scroll: () => {}, live: () => {} });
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
test('every text has its French, with the same holes', () => {
  const holes = s => (String(typeof s === 'object' ? s.other : s).match(/%(?:\d+\$)?(?:lld|@|d)/g) || []).length;
  for (const [key, en] of Object.entries(STRINGS.en)) { assert.ok(key in STRINGS.fr, key); assert.equal(holes(STRINGS.fr[key]), holes(en), key); }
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

// The probes' helpers, and the checks a script adds, read without a window.
const probePage = (...scripts) => {
  const page = { navigator: {}, addEventListener() {} };
  page.window = page; vm.createContext(page);
  for (const f of ['lib.js', ...scripts]) vm.runInContext(readFileSync(new URL('./' + f, import.meta.url), 'utf8'), page);
  return page;
};

test('a session Oort starts itself counts the life of its game, however slow the machine', () => {
  const { P } = probePage(), at = Date.parse, asked = at('2026-12-24T22:55:09.300Z');
  const game = (created, left) => `${created} game pid=772 created=${created} main=${created}\n${left} game pid=772 leaving\n`;
  // Lunar Observatory on ARM64, run 51678908568: three seconds asleep, 3.2 s from its creation to its end.
  const usual = game('2026-12-24T22:55:09.4013339Z', '2026-12-24T22:55:12.6415199Z');
  assert.deepEqual({ ...P.counted(usual, asked, 3) }, { ok: true, seconds: 3, life: 3.2, wait: 0.1 });
  // The same game slow to end: eleven seconds are right if it lived eleven, and wrong if it lived three.
  const slow = game('2026-12-24T22:55:09.4013339Z', '2026-12-24T22:55:20.4013339Z');
  assert.equal(P.counted(slow, asked, 11).ok, true);
  assert.equal(P.counted(usual, asked, 11).ok, false, 'time the game did not live');
  assert.equal(P.counted(slow, asked, 3).ok, false, 'time the game lived, lost');
  assert.equal(P.counted('', asked, 3).ok, false, 'no game, no time');
  assert.equal(P.counted(usual.split('\n')[0], asked, 3).ok, false, 'a game that did not leave');
  // The tolerance itself: a second less, two more.
  assert.deepEqual([2, 3, 5, 6].map(s => P.counted(usual, asked, s).ok), [false, true, true, false]);
  // Windows gave the number of an earlier game again: its end is not this one's.
  const earlier = game('2026-12-24T22:40:00.0000000Z', '2026-12-24T22:40:03.2000000Z');
  assert.deepEqual({ ...P.counted(earlier + usual, asked, 3) }, { ok: true, seconds: 3, life: 3.2, wait: 0.1 });
});

test('a script keeps its fixed bounds beside the life of the game, and names the one that broke', async () => {
  const at = Date.parse, asked = at('2026-12-24T22:55:09.300Z');
  const broken = async (seconds, created, left) => {
    const page = probePage(), said = [];
    Object.assign(page, { SYSTEM: 'windows', RUN: 'run', setTimeout });
    page.oortHost = payload => {
      const { id, command, args } = JSON.parse(payload);
      if (command === 'report') said.push(args[0]);
      const trace = `${created} game pid=772 created=${created} main=${created}\n${left} game pid=772 leaving\n`;
      setTimeout(() => page.hostReply(id, command === 'read' && args[0] === 'run/trace-play.txt' ? trace : null));
    };
    await page.P.played(asked, seconds, 2, 6);
    assert.equal(page.P.fails, said.filter(l => l.startsWith('FAIL')).length);
    return said.filter(l => l.startsWith('FAIL')).map(l => /played as long|played|lived|came/.exec(l)[0]);
  };
  assert.deepEqual(await broken(3, '2026-12-24T22:55:09.401Z', '2026-12-24T22:55:12.641Z'), []);
  // Eleven seconds, as on 30 November: the game's own, or Oort's.
  assert.deepEqual(await broken(11, '2026-12-24T22:55:09.401Z', '2026-12-24T22:55:20.401Z'), ['played', 'lived']);
  assert.deepEqual(await broken(11, '2026-12-24T22:55:09.401Z', '2026-12-24T22:55:12.641Z'), ['played', 'played as long']);
  // Within the bounds, and still not this game's time.
  assert.deepEqual(await broken(6, '2026-12-24T22:55:09.401Z', '2026-12-24T22:55:12.641Z'), ['played as long']);
  assert.deepEqual(await broken(3, '2026-12-24T22:55:49.401Z', '2026-12-24T22:55:52.641Z'), ['came']);
});

test('a session started by a stub ends with the game, however slow the two are to start', () => {
  const { P } = probePage(), at = Date.parse;
  // Coast Runner on ARM64, run 51710672185: 2.4 s for the stub to start, 1.4 s for the game, then its four seconds.
  const stub = '2026-12-25T02:59:46.5768655Z game pid=8364 created=2026-12-25T02:59:44.0947143Z main=2026-12-25T02:59:46.4573604Z\n2026-12-25T02:59:46.6663871Z game pid=8364 leaving\n';
  const game = '2026-12-25T02:59:48.2034472Z game pid=8104 created=2026-12-25T02:59:46.6409912Z main=2026-12-25T02:59:48.0725486Z\n';
  const left = '2026-12-25T02:59:52.2516167Z game pid=8104 leaving\n', asked = at('2026-12-25T02:59:43.990Z');
  const ended = (trace, when) => P.followed(trace, asked, at(when), 2);
  assert.deepEqual({ ...ended(stub + game + left, '2026-12-25T02:59:52.690Z') }, { ok: true, programs: 2, life: 8.2, late: 0.4 });
  assert.equal(ended(stub + game + left, '2026-12-25T02:59:53.300Z').ok, false, 'the end seen more than a second late');
  assert.equal(ended(stub + game + left, '2026-12-25T02:59:50.000Z').ok, false, 'over while the game runs');
  assert.equal(ended(stub + game, '2026-12-25T02:59:46.700Z').ok, false, 'over with the stub: the game did not leave');
  assert.equal(ended(stub, '2026-12-25T02:59:46.700Z').ok, false, 'over with the stub, before the game could write');
  assert.equal(ended('', '2026-12-25T02:59:46.700Z').ok, false, 'no game');
});

test('a controller button on a page that lost the front fails, and names who has it', async () => {
  const page = probePage(), said = [];
  let focused = true;
  page.document = { hidden: false, hasFocus: () => focused };
  page.performance = performance; page.setTimeout = setTimeout;
  page.oortHost = payload => {
    const { id, command, args } = JSON.parse(payload);
    if (command === 'report') said.push(args[0]);
    if (command === 'front') focused = true;
    setTimeout(() => page.hostReply(id, command === 'state' ? { frontTitle: 'wsl.exe' } : null));
  };
  page.P.pad();
  await page.P.button(0, 1);
  assert.deepEqual([page.P.fails, said], [0, []], 'in front, nothing is said');
  focused = false;
  await page.P.button(0, 1);
  assert.equal(page.P.fails, 1);
  assert.match(said[0], /^FAIL .*wsl\.exe/);
  assert.equal(focused, true, 'the front is taken back, so the rest of the script still tells something');
});

test('a Steam session counts the game, to the look, and never the wait before it', () => {
  // steam.js's own check, read without a window (its probe does not run here).
  const page = probePage('steam.js');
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
  assert.deepEqual({ ...page.playTime(runs[1].trace, at(runs[1].asked), at(runs[1].playing), 26) }, { ok: true, seconds: 26, life: 26.5, wait: 7.2, late: 0.3 });
  assert.equal(page.playTime(earlier, at(runs[0].asked), at(runs[0].playing), 4).ok, false, 'no game after the request');
  // The second session (Glass Orchard, another drive) reads the same trace, after the first game: the game it compares
  // is the one created after its own request. Times from run 47379375027 (ARM64): Steam asked at 17:12:08.66, the game
  // lived 17:12:09.695 to 17:12:14.967, Oort counted 4 s; the request and « playing » are put just before and after.
  const both = runs[1].trace + game(12076, '2026-12-04T17:12:09.6954290Z', '2026-12-04T17:12:14.9667721Z');
  const again = { asked: at('2026-12-04T17:12:07.600Z'), playing: at('2026-12-04T17:12:10.200Z') };
  assert.deepEqual({ ...page.playTime(both, again.asked, again.playing, 4) }, { ok: true, seconds: 4, life: 5.3, wait: 2.1, late: 0.5 });
  // Counted from the request, or more than the game lived: refused, as for the first session.
  assert.equal(page.playTime(both, again.asked, again.playing, Math.round((at('2026-12-04T17:12:14.9667721Z') - again.asked) / 1000)).ok, false, 'second session from the request');
  assert.equal(page.playTime(both, again.asked, again.playing, 7).ok, false, 'second session longer than its game');
  // Its request taken before the first game: both games are its life, and 4 s is refused.
  assert.equal(page.playTime(both, at(runs[1].asked), again.playing, 4).ok, false, 'the game after this request, not an earlier one');
  // A busy runner: Oort said « playing » 1.4 s after the start, so 2 s of 5.3 is right. Said at once, 2 s is too little.
  const start = again.asked + 1000, busy = game(5, new Date(start).toISOString(), new Date(start + 5300).toISOString());
  assert.equal(page.playTime(busy, again.asked, start + 1400, 2).ok, true, 'what a late look lost is known');
  assert.equal(page.playTime(busy, again.asked, start + 300, 2).ok, false, 'a prompt look loses less');
  assert.equal(page.playTime(busy, again.asked, start + 5000, 1).ok, false, 'and never more than two looks at the start');
  assert.equal(page.playTime(busy, again.asked, null, 5).ok, false, 'playing was never said');
  assert.equal(page.playTime(busy, again.asked, start - 1000, 5).ok, false, 'playing said before the game came');
  // Steam ends the game after 2 s and starts it again 5 s later: one life, whether or not the first wrote anything more.
  const second = game(7, new Date(start + 7000).toISOString(), new Date(start + 10400).toISOString());
  const restarted = `${new Date(start).toISOString()} game pid=6 created=${new Date(start).toISOString()}\n${second}`;
  assert.equal(page.playTime(restarted, again.asked, start + 500, 10).ok, true, 'one session across the restart');
  assert.equal(page.playTime(restarted, again.asked, start + 7400, 3).ok, false, 'only the second start is not the session');
  assert.equal(page.playTime(restarted, again.asked, start + 500, 2).ok, false, 'only the first start is not the session');
});
