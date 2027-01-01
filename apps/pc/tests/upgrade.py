#!/usr/bin/env python3
"""Write a synthetic library with a published version, read it after the update, then go back to that version.
No game runs. usage: upgrade.py before|after|back <oort-core> <folder> <version>"""
from contextlib import contextmanager
import json
import os
from pathlib import Path
import subprocess
import sys
import time

phase, core, folder, expected = sys.argv[1:]
root = Path(folder).resolve()
home = root / 'upgrade-home'
home.mkdir(exist_ok=True)
args = [core, '--data', str(root / 'upgrade-data'), '--system', 'linux', '--home', str(home)]


@contextmanager
def connect():
    with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
                          env={**os.environ, 'HOME': str(home)}) as child:
        def ask(method, **params):
            child.stdin.write(json.dumps({'id': 1, 'method': method, 'params': params}) + '\n')
            child.stdin.flush()
            reply = json.loads(child.stdout.readline())
            assert 'error' not in reply, reply
            return reply['result']

        yield ask
        child.stdin.close()
        assert child.wait() == 0


def played(ask, name):
    """A favorite and a session of a second: what a player changes most."""
    game = next(g for g in ask('library')['games'] if g['name'] == name)
    ask('game.favorite', id=game['id'], on=True)
    session = ask('session.start', id=game['id'])
    time.sleep(1)
    ask('session.end', session=session)


def read():
    """From disk: the live core has subsecond dates that its store does not keep."""
    with connect() as ask:
        hello = ask('hello')
        assert hello['version'] == expected, hello['version']
        games = sorted([g['id'], g['name'], g['favorite'], g['seconds'], g['last']] for g in ask('library')['games'])
        # What the library keeps, in the fields every version answers: a newer core adds facts (a program's game id,
        # whether its file is found) that an older one never had.
        folders = ask('folders')
        return {'games': games, 'palette': hello['view']['palette'], 'guide': hello['guide']['open'],
                'profiles': [[p['id'], p['name'], p['favorites']] for p in ask('profiles')['list']],
                'sources': {'folders': folders['folders'],
                            'programs': [{k: p[k] for k in ('key', 'name', 'path')} for p in folders['programs']]}}


def same(name, state, when):
    kept = json.loads((root / name).read_text(encoding='utf8'))
    for key, value in state.items():
        assert kept[key] == value, f'{key} changed after {when}: {kept[key]} became {value}'
    # A core that cannot read a file puts it aside and starts it empty.
    aside = [p.name for p in (root / 'upgrade-data').glob('*-unreadable-*')]
    assert not aside, aside


def keep(name, state):
    (root / name).write_text(json.dumps(state), encoding='utf8')


assert phase in ('before', 'after', 'back'), phase
if phase == 'before':
    with connect() as ask:
        actual = ask('hello')['version']
        assert actual == expected, (expected, actual)
        ask('folders.add', path=str(root / 'games'))
        ask('programs.add', program=str(root / 'emulator'), name='Old program')
        played(ask, 'Lunar Observatory')
        ask('settings.set', id='colorThemeID', value='nord')
        ask('settings.save')
        ask('guide', seen=True)

state = read()
games, sources = state['games'], state['sources']
if phase == 'before':
    assert state['palette'] == 'nord', state['palette']
    assert len(games) > 20 and any(g[1] == 'Old program' for g in games)
    assert any(g[1] == 'Lunar Observatory' and g[2] and g[3] > 0 and g[4] for g in games)
    assert len(sources['folders']) == 1 and sources['folders'][0]['found'], sources
    keep('upgrade-library.json', state)
elif phase == 'after':
    same('upgrade-library.json', state, 'the update')
    # The new version writes each of its files, for the way back.
    with connect() as ask:
        played(ask, 'Quiet Engine')
        ask('programs.rename', key=sources['programs'][0]['key'], name='Renamed program')
        ask('profiles.add', name='Second')
        ask('settings.set', id='colorThemeID', value='gruvbox')
        ask('settings.save')
        ask('guide', seen=True)
    written = read()
    assert written['palette'] == 'gruvbox' and len(written['profiles']) == 2, written
    assert sum(g[2] and g[3] > 0 for g in written['games']) == 2, written['games']
    keep('upgrade-written.json', written)
else:
    same('upgrade-written.json', state, 'going back')
print(phase, expected, len(games), 'games')
