"""Site data and release rendering. Published snapshots predate the shared version."""
import html, json, re
from pathlib import Path
S = Path(__file__).resolve().parent
REPO = 'https://github.com/sofianbll/oort-nx'
SITE = 'https://oortnx.web.app/'
e = html.escape

def key(v):
    core, _, pre = v.partition('-'); n = [int(x) for x in core.split('.')]
    stage, _, k = pre.partition('.'); return n, ['alpha', 'beta', 'rc', ''].index(stage), int(k or 0)
REL = []
ORDER = ['mac', 'windows', 'linux', 'android', 'ios']

def load_releases(current):
    archives = [json.loads(p.read_text(encoding='utf-8')) for p in sorted((S / 'versions').glob('*.json'))]
    # Keep the order of the three 0.1.0-alpha.1 entries already published on the same day.
    ties = ['ios', 'linux', 'windows', 'android', 'mac']
    REL[:] = sorted([*(r for r in archives if r['published']), *current],
                    key=lambda r: (r['date'], r['platforms'] == ['mac'], key(r['v']),
                                   ties.index(r['platforms'][0])), reverse=True)
    for r in REL: r['slug'] = r.get('slug') or r['v']

def ic(d, w=2): return f'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">{d}</svg>'
PIC = dict(mac=ic('<rect x="4.500" y="5" width="15" height="10.500" rx="2"/><path d="M2.500 19h19"/>'),
  windows=ic('<rect x="3.500" y="4.500" width="17" height="11.500" rx="2"/><path d="M12 16v4M8 20h8"/>'),
  linux=ic('<rect x="3.500" y="4.500" width="17" height="15" rx="2.500"/><path d="m7.500 9.500 3 2.500-3 2.500M13 15h3.500"/>'),
  android=ic('<rect x="7" y="2.500" width="10" height="19" rx="2.600"/><path d="M11 18.500h2"/>'),
  ios=ic('<rect x="3" y="4" width="12" height="16" rx="2.400"/><rect x="13.500" y="9.500" width="7.500" height="12" rx="2" fill="var(--panel)"/>'))
DL = ic('<path d="M12 4v10.500m-4.700-4.200 4.700 4.500 4.700-4.500M5 19.500h14"/>', 2.2)
GO = ic('<path d="M7 17 17 7M9 7h8v8"/>', 2.2)
COPY = ic('<rect x="8.500" y="8.500" width="11" height="11" rx="2.500"/><path d="M15.500 5.500a2 2 0 0 0-2-2h-7a3 3 0 0 0-3 3v7a2 2 0 0 0 2 2"/>')
PN = dict(fr=dict(mac='Mac', windows='Windows', linux='Linux', android='Android', ios='iPhone et iPad'),
          en=dict(mac='Mac', windows='Windows', linux='Linux', android='Android', ios='iPhone and iPad'))

T = dict(
 fr=dict(all='Tout', groups=dict(new='Nouveau', better='Mieux', fixed='Réparé'), know='À savoir', migrate='Tu viens de la 0.3.0', nottried='Pas encore essayé', install='Installer',
  latest='La dernière', draft='Brouillon', page='Ouvrir la page', github='Sur GitHub', files='Fichiers', copy='Copier l’empreinte', copied='Copiée', back='Toutes les versions',
  change=('un changement', '{} changements'), h='Le journal.', lead='Un point par changement. Le Soleil, c’est toi qui joues.', filt='Filtrer par système', older='Avant, Oort NX s’appelait Arcane', olderp='Les versions de 0.2.1 sont dans le dépôt d’origine.',
  prev='Plus ancienne', next='Plus récente', feed='S’abonner (flux Atom)', months='janvier février mars avril mai juin juillet août septembre octobre novembre décembre'.split(), date='{d} {m} {y}', first='1er'),
 en=dict(all='All', groups=dict(new='New', better='Better', fixed='Fixed'), know='Good to know', migrate='Coming from 0.3.0', nottried='Not tried yet', install='Install',
  latest='Latest', draft='Draft', page='Open the page', github='On GitHub', files='Files', copy='Copy the checksum', copied='Copied', back='All releases',
  change=('one change', '{} changes'), h='The journal.', lead='One dot per change. The Sun is you, playing.', filt='Filter by system', older='Before, Oort NX was called Arcane', olderp='The 0.2.1 releases are in the original repository.',
  prev='Older', next='Newer', feed='Subscribe (Atom feed)', months='January February March April May June July August September October November December'.split(), date='{m} {d}, {y}', first='1'))

def date(l, iso):
    y, m, d = iso.split('-'); return T[l]['date'].format(d=T[l]['first'] if int(d) == 1 else int(d), m=T[l]['months'][int(m) - 1], y=y)
def size(l, n): s = f'{n/1e6:.1f}' if n < 1e7 else f'{n/1e6:.0f}'; return s.replace('.', ',') + ' Mo' if l == 'fr' else s + ' MB'
def file_size(l, f): return f' · {size(l, f["size"])}' if f['size'] is not None else ''
def groups(l, r): return r['notes'][l] if 'notes' in r else r['groups']
def count(l, r): n = sum(map(len, groups(l, r).values())); a, b = T[l]['change']; return a if n == 1 else b.format(n)
def stage(v):
    p = v.partition('-')[2]; return p.split('.')[0] if p else ''
def asset(r, f): return f"https://github.com/{r['repo']}/releases/download/{r['tag']}/{f['name']}"
def plats(l, r): return ''.join(f'<span class="plat">{PIC[p]}{PN[l][p]}</span>' for p in r['platforms'])
def emblem(r): return f'<canvas class="emb" data-n="{",".join(str(len(groups("en", r).get(g, []))) for g in ("new", "better", "fixed"))}" aria-hidden="true"></canvas>'

def download_target(l, f):
    platform, name = f['p'], f['name']
    if platform == 'windows' and name.endswith(('-x64-setup.exe', '-arm64-setup.exe')):
        return f'{PN[l][platform]} {name.split("-")[-2].replace("arm64", "ARM64")}'
    if platform in ('mac', 'linux'):
        return f'{PN[l][platform]} · {name.rsplit(".", 1)[-1]}'
    return PN[l][platform]

def files(l, r, *, installer=False):
    t = T[l]
    if not r['files']: return ''
    rows = []
    for f in r['files']:
        label = DT[l]['get'].format(download_target(l, f)) if installer else PN[l][f['p']]
        digest = f'<code>{f["sha"]}</code>' if installer else ''
        checksum = (f'<button class="sha" data-sha="{f["sha"]}" data-done="{t["copied"]}">{COPY}<span>{t["copy"]}</span>{digest}</button>'
                    if f['sha'] else '')
        metadata = e(f['name']) + file_size(l, f)
        if installer and f['size'] is not None:
            amount = f'{f["size"] / 1e6:.2f}'
            unit = 'MB'
            if l == 'fr':
                amount, unit = amount.replace('.', ','), 'Mo'
            metadata = f'{e(f["name"])} · <small data-size="{f["size"]}">{amount} {unit}</small>'
        rows.append(f'<li><a class="file" href="{asset(r, f)}">{DL}<span><strong>{label}</strong><span>{metadata}</span></span></a>{checksum}</li>')
    cls = 'files install-files' if installer else 'files'
    return f'<div class="{cls}"><ul>{"".join(rows)}</ul></div>'

def details(l, r):
    for k in ('know', 'migrate', 'nottried', 'install'):
        if r.get(k):
            v = r[k][l]
            if k == 'install' and r.get('upgrade'):
                v = [r['upgrade'][l], *(v if isinstance(v, list) else [v])]
            yield k, v

def body(l, r, hx='h4'):
    t = T[l]; out = []; n = 0
    for g in ('new', 'better', 'fixed'):
        li = groups(l, r).get(g) or []
        if not li: continue
        rows = []
        for i in li:
            a, b = (i, '') if 'notes' in r else i[l]; rows.append(f'<li data-i="{n}"><i class="dot {g}" aria-hidden="true"></i><div><strong>{e(a)}</strong>{f"<p>{e(b)}</p>" if b else ""}</div></li>'); n += 1
        out.append(f'<section class="grp"><{hx}>{t["groups"][g]}</{hx}><ul class="chg">{"".join(rows)}</ul></section>')
    out += [f'<details class="fold"><summary>{t[k]}<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg></summary><div>' + (''.join(f'<p>{e(x)}</p>' for x in v) if isinstance(v, list) else f'<p>{e(v)}</p>') + '</div></details>' for k, v in details(l, r)]
    return ''.join(out) + files(l, r)

def head(l, r, i, link, hx='h3'):
    t = T[l]; tag = f'<span class="tag now">{t["latest"]}</span>' if i == 0 and r['published'] else ('' if r['published'] else f'<span class="tag">{t["draft"]}</span>')
    n = f'<a href="{link}">{e(r["v"])}</a>' if link else e(r['v'])
    return f'<header><div class="ver"><{hx}>{n}</{hx}>{tag}</div><p class="meta"><time datetime="{r["date"]}">{date(l, r["date"])}</time>{plats(l, r)}<span>{count(l, r)}</span></p><p class="ttl">{e(r["title"][l])}</p><p class="lead">{e(r["lead"][l])}</p></header>'

def journal(l, base):
    t = T[l]; have = [p for p in ORDER if any(p in r['platforms'] for r in REL)]
    chips = '' if len(have) < 2 else f'<div class="chips" role="group" aria-label="{t["filt"]}"><button aria-pressed="true" data-p="">{t["all"]}</button>' + ''.join(f'<button aria-pressed="false" data-p="{p}">{PIC[p]}{PN[l][p]}</button>' for p in have) + '</div>'
    arts = ''.join(f'<article class="rel" id="v-{r["slug"]}" data-p="{" ".join(r["platforms"])}"><div class="mini">{emblem(r)}</div><div class="rb">{head(l, r, i, f"versions/{r['slug']}/")}{body(l, r)}</div></article>' for i, r in enumerate(REL))
    return f'<section class="sec" id="versions" data-v="versions"><div class="say"><h2>{t["h"]}</h2><p class="lead">{t["lead"]}</p></div>{chips}<div class="jrn"><aside aria-hidden="true"><div class="stick"><canvas id="grand"></canvas><p class="big"></p><p class="sub2"></p></div></aside><div class="rels">{arts}<div class="older"><strong>{t["older"]}</strong><p>{t["olderp"]}</p><a class="link" href="https://github.com/sofianbll/NxLibrary/releases">github.com/sofianbll/NxLibrary</a><a class="link" href="feed.xml">{t["feed"]}</a></div></div></div></section>'

# ---------------------------------------------------------------- downloads
APPLE = dict(fr='https://support.apple.com/fr-fr/102445', en='https://support.apple.com/en-us/102445')
P = dict(
 mac=dict(need=dict(fr='macOS 26 ou plus récent · puce Apple', en='macOS 26 or later · Apple silicon'),
  steps=dict(fr=[('Télécharge', 'Le bouton te donne un fichier DMG. Ouvre-le.'), ('Glisse', 'Dépose Oort NX dans le dossier Applications.'), ('Ouvre', 'La première fois, macOS refuse. C’est prévu, lis en dessous.')],
             en=[('Download', 'The button gives you a DMG file. Open it.'), ('Drag', 'Drop Oort NX into the Applications folder.'), ('Open', 'The first time, macOS refuses. That is expected, read below.')]),
  gate=dict(fr=('macOS refuse de l’ouvrir ?', ['L’app n’est pas signée par Apple. Ouvre <strong>Réglages Système</strong>, puis <strong>Confidentialité et sécurité</strong>, descends et choisis <strong>Ouvrir quand même</strong>.', 'Ne le fais que pour un fichier téléchargé ici. Si macOS dit que l’app est endommagée, retélécharge-la.', f'<a href="{APPLE["fr"]}">Les explications d’Apple</a>', 'Pour compiler un jeu Switch, il faut aussi macOS 26.6 et Xcode 27.2, tes propres fichiers et tes propres clés.']),
            en=('macOS won’t open it?', ['The app is not signed by Apple. Open <strong>System Settings</strong>, then <strong>Privacy &amp; Security</strong>, scroll down and choose <strong>Open Anyway</strong>.', 'Only do this for a file downloaded here. If macOS says the app is damaged, download it again.', f'<a href="{APPLE["en"]}">Apple’s explanation</a>', 'Compiling a Switch game also needs macOS 26.6 and Xcode 27.2, your own files and your own keys.']))),
 windows=dict(need=dict(fr='Windows 10 ou 11 · x64 ; Windows 11 sur ARM · ARM64', en='Windows 10 or 11 · x64; Windows 11 on ARM · ARM64'),
  steps=dict(fr=[('Télécharge', 'Le bouton te donne un installateur.'), ('Lance-le', 'Windows peut prévenir que l’éditeur est inconnu. C’est prévu, lis en dessous.'), ('Ajoute un jeu', 'Choisis un programme ou un émulateur que tu as déjà.')],
             en=[('Download', 'The button gives you an installer.'), ('Run it', 'Windows may warn that the publisher is unknown. That is expected, read below.'), ('Add a game', 'Choose a program or an emulator you already have.')]),
  gate=dict(fr=('Windows affiche un avertissement ?', ['L’alpha n’est pas signée. Choisis <strong>Informations complémentaires</strong>, puis <strong>Exécuter quand même</strong>.', 'Ne le fais que pour un fichier téléchargé ici, après avoir comparé son empreinte.']),
            en=('Windows shows a warning?', ['The alpha is not signed. Choose <strong>More info</strong>, then <strong>Run anyway</strong>.', 'Only do this for a file downloaded here, after comparing its checksum.']))),
 linux=dict(need=dict(fr='Ubuntu 24.04, Debian 12 et proches · x64', en='Ubuntu 24.04, Debian 12 and similar · x64'),
  steps=dict(fr=[('Télécharge', 'Le bouton te donne un paquet .deb.'), ('Installe', 'Ouvre-le avec ta logithèque.'), ('Ouvre', 'Puis ajoute un jeu ou un émulateur que tu as déjà.')],
             en=[('Download', 'The button gives you a .deb package.'), ('Install', 'Open it with your software center.'), ('Open', 'Then add a game or an emulator you already have.')]), gate=None),
 android=dict(need=dict(fr='Android 10 ou plus récent', en='Android 10 or later'),
  steps=dict(fr=[('Télécharge', 'Le bouton te donne un APK.'), ('Autorise', 'Android demande si ton navigateur peut installer des apps.'), ('Ouvre', 'Oort trouve les jeux nx2android déjà installés.')],
             en=[('Download', 'The button gives you an APK.'), ('Allow', 'Android asks whether your browser may install apps.'), ('Open', 'Oort finds the nx2android games already installed.')]),
  gate=dict(fr=('Pourquoi Android demande ?', ['L’alpha ne vient pas d’un magasin. Elle ne demande aucun accès au réseau ni à tes fichiers.', 'Sa clé de signature est provisoire : la version finale s’installera à côté.']),
             en=('Why does Android ask?', ['The alpha does not come from a store. It asks for no access to the network or to your files.', 'Its signing key is provisional: the final release will install alongside it.']))),
 ios=dict(need=dict(fr='iOS ou iPadOS 26 ou plus récent', en='iOS or iPadOS 26 or later'),
  steps=dict(fr=[('Télécharge', 'Le bouton te donne un IPA non signé.'), ('Signe-le', 'Avec SideStore ou iloader, sans Mac si tu veux. Le guide iPhone dit comment.'), ('Ouvre', 'Un compte gratuit demande de le refaire tous les sept jours.')],
             en=[('Download', 'The button gives you an unsigned IPA.'), ('Sign it', 'With SideStore or iloader, without a Mac if you like. The iPhone guide says how.'), ('Open', 'A free account asks you to do it again every seven days.')]),
  gate=dict(fr=('Est-ce qu’on peut y jouer ?', ['Pas encore. Les écrans sont là, aucun jeu n’a été compilé pour iPhone par nous.', 'Jamais essayé sur un vrai appareil : seulement sur un simulateur.']),
            en=('Can I play on it?', ['Not yet. The screens are there, we have not compiled any game for iPhone.', 'Never tried on a real device: only in a simulator.']))))
DT = dict(fr=dict(h='Installe-le.', lead='Choisis ton appareil. Cinq minutes.', pick='Ton appareil', soon='En préparation', soonp='Le code est public, le fichier n’est pas encore prêt. Il paraîtra ici quand il aura été ouvert pour de vrai.', code='Voir le code', get='Télécharger pour {}', notes='Ce qui change', sha='Empreinte SHA-256', here='Le tien'),
          en=dict(h='Install it.', lead='Choose your device. Five minutes.', pick='Your device', soon='In preparation', soonp='The code is public, the file is not ready yet. It will appear here once it has really been opened.', code='See the code', get='Download for {}', notes='What changes', sha='SHA-256 checksum', here='Yours'))
BRANCH = dict(windows='alpha/windows', linux='alpha/windows', android='alpha/android', ios='alpha/ios')
def newest(p):
    for r in sorted((r for r in REL if p in r['platforms'] and any(f['p'] == p for f in r['files'])), key=lambda r: key(r['v']), reverse=True): return r
def installer(l):
    d = DT[l]; tabs = panels = ''
    for p in ORDER:
        r = newest(p); st = f'{r["v"]}' if r else d['soon']
        tabs += f'<button role="tab" id="t-{p}" aria-controls="d-{p}" aria-selected="{"true" if p == "mac" else "false"}" tabindex="{0 if p == "mac" else -1}" data-p="{p}" class="{"" if r else "soon"}">{PIC[p]}<span><strong>{PN[l][p]}</strong><em>{st}</em></span></button>'
        if r:
            fs = [f for f in r['files'] if f['p'] == p]
            need = P[p]['need'][l]
            windows_x64_only = p == 'windows' and all(g['name'].endswith('-x64-setup.exe') for g in fs)
            if windows_x64_only:
                need = need.split(';' if l == 'en' else ' ;', 1)[0]
            top = f'<div class="get"><div><p class="st">{e(r["v"])} · {date(l, r["date"])}</p><p class="quiet">{need}</p></div><div class="acts"><a class="btn ghost" href="#v-{r["slug"]}">{d["notes"]}</a></div>{files(l, {**r, "files": fs}, installer=True)}</div>'
            if windows_x64_only:
                arm = next(((old, f) for old in REL for f in old['files']
                            if f['p'] == p and f['name'].endswith('-arm64-setup.exe')), None)
                if arm:
                    old, fallback = arm
                    message = {'fr': 'Windows sur ARM reste en {}.', 'en': 'Windows on ARM stays on {}.'}
                    top += f'<p class="quiet">{message[l].format(old["v"])}</p>{files(l, {**old, "files": [fallback]}, installer=True)}'
        else: top = f'<div class="get wait"><div><p class="st">{d["soon"]}</p><p class="quiet">{P[p]["need"][l]}</p></div><p>{d["soonp"]}</p><div class="acts"><a class="btn ghost" href="{REPO}/tree/{BRANCH[p]}">{d["code"]}</a><a class="btn ghost" href="#route-{ {"windows":"windows","linux":"windows"}.get(p, "mobile") }">{ {"fr":"Sa place sur la route","en":"Its place on the route"}[l] }</a></div></div>'
        steps = '<ol class="steps">' + ''.join(f'<li><canvas aria-hidden="true"></canvas><div><h3>{a}</h3><p>{b}</p></div></li>' for a, b in P[p]['steps'][l]) + '</ol>' if r else ''
        upgrade = f'<p>{e(r["upgrade"][l])}</p>' if r and r.get('upgrade') else ''
        g = P[p]['gate']; gate = f'<div class="gate"><h3>{g[l][0]}</h3><div>{"".join(f"<p>{x}</p>" for x in g[l][1])}</div></div>' if g and r else ''
        panels += f'<div class="dpanel" role="tabpanel" id="d-{p}" aria-labelledby="t-{p}" data-p="{p}"{"" if p == "mac" else " hidden"}>{top}{upgrade}{steps}{gate}</div>'
    return f'<section class="sec" id="installer" data-v="installer"><div class="say"><h2>{d["h"]}</h2><p class="lead">{d["lead"]}</p></div><div class="picker" role="tablist" aria-label="{d["pick"]}" data-here="{d["here"]}">{tabs}</div>{panels}</section>'
def offers(l): return {p: dict(u=asset(r, f), t=DT[l]['get'].format(download_target(l, f)), c=f"{r['v']} · { {'fr':'gratuit, code ouvert','en':'free, open source'}[l] } · {P[p]['need'][l]}") for p in ORDER if (r := newest(p)) and (f := next(f for f in r['files'] if f['p'] == p))}

# ---------------------------------------------------------------- the route
# (id, platforms, words, steps). A step: 'ok' done, 'now' under way, 'next' later, 'idea'.
R = dict(
 fr=dict(h='La route.', lead='Plus c’est loin du Soleil, plus c’est loin. Aucune date promise.', l='Étapes de la route', st=dict(ok='Fait', now='En cours', next='Ensuite', idea='Une idée'), of='{} sur {}', idea=('Proposer une idée', REPO + '/issues'), stops=[
  ('mac', 'Mac', 'Maintenant', 'Tout commence ici : tes jeux réunis, à la manette, au clavier ou à la souris.', [('ok', 'Une bibliothèque, quatre onglets, une recherche'), ('ok', 'Des sons et un nuage fabriqués par l’app'), ('ok', 'Des réglages rangés, une page par jeu'), ('now', 'Les pièces de ce site dans tous les écrans'), ('now', 'Un vrai Google Drive, essayé de bout en bout'), ('next', 'La signature d’Apple')]),
  ('windows', 'Windows et Linux', '0.1.0-alpha.3', 'Le même Oort, avec d’autres moteurs pour lancer tes jeux.', [('ok', 'La bibliothèque, les réglages et la manette'), ('ok', 'De faux jeux lancés, suivis et fermés'), ('ok', 'Une première alpha, ouverte sous Windows et Linux'), ('ok', 'Un vrai PC, un vrai jeu lancé'), ('ok', 'Jeux Steam, icônes et premier lancement guidé'), ('ok', 'Centre de contrôle et commandes comme sur Mac')]),
  ('mobile', 'iPhone, iPad, Android', 'En cours', 'Des écrans faits pour le pouce. Le moteur, lui, est dans chaque jeu compilé.', [('ok', 'La couverture à glisser, Jouer sous le pouce'), ('ok', 'Une première alpha de chaque côté'), ('now', 'Un vrai téléphone, un premier jeu')]),
  ('cloud', 'Ta bibliothèque, partout', 'Ensuite', 'Le même Google Drive que ton Mac, depuis le téléphone. Facultatif, et débranché quand tu veux.', [('ok', 'Lire et télécharger, contre un faux Drive'), ('now', 'Les écrans du téléphone'), ('next', 'Ton ordinateur compile, ton téléphone télécharge')]),
  ('moteurs', 'D’autres moteurs, d’autres boutiques', 'Plus tard', 'Brancher un moteur ou une boutique sans changer Oort. Chacun marche aussi sans lui.', [('next', 'Un guide « ajouter un moteur »'), ('next', 'Steam, puis Epic et GOG'), ('next', 'Une page qui dit ce qu’Oort lit, écrit et envoie')]),
  ('nuage', 'Le nuage', 'Des idées', 'Tout au bord, là où naissent les comètes. Rien n’y est promis.', [('idea', 'Des widgets pendant le jeu'), ('idea', 'Compiler à distance'), ('idea', 'La tienne')])]),
 en=dict(h='The route.', lead='The farther from the Sun, the farther away. No date promised.', l='Steps of the route', st=dict(ok='Done', now='Under way', next='Next', idea='An idea'), of='{} of {}', idea=('Suggest an idea', REPO + '/issues'), stops=[
  ('mac', 'Mac', 'Now', 'It all starts here: your games together, with a controller, the keyboard or the mouse.', [('ok', 'One library, four tabs, one search'), ('ok', 'Sounds and a cloud made by the app'), ('ok', 'Tidy settings, one page per game'), ('now', 'The pieces of this site in every screen'), ('now', 'A real Google Drive, tried end to end'), ('next', 'Apple’s signature')]),
  ('windows', 'Windows and Linux', '0.1.0-alpha.3', 'The same Oort, with other engines to start your games.', [('ok', 'The library, settings and controller'), ('ok', 'Made-up games started, followed and closed'), ('ok', 'A first alpha, opened on Windows and Linux'), ('ok', 'A real PC, a real game started'), ('ok', 'Steam games, icons and a guided first launch'), ('ok', 'Control center and controls as on Mac')]),
  ('mobile', 'iPhone, iPad, Android', 'Under way', 'Screens made for the thumb. The engine lives in each compiled game.', [('ok', 'A cover you swipe, Play under the thumb'), ('ok', 'A first alpha on each side'), ('now', 'A real phone, a first game')]),
  ('cloud', 'Your library, everywhere', 'Next', 'The same Google Drive as your Mac, from the phone. Optional, and unplugged whenever you like.', [('ok', 'Read and download, against a fake Drive'), ('now', 'The phone screens'), ('next', 'Your computer compiles, your phone downloads')]),
  ('moteurs', 'Other engines, other stores', 'Later', 'Plug in an engine or a store without changing Oort. Each also works without it.', [('next', 'An “add an engine” guide'), ('next', 'Steam, then Epic and GOG'), ('next', 'A page that says what Oort reads, writes and sends')]),
  ('nuage', 'The cloud', 'Ideas', 'At the very edge, where comets are born. Nothing is promised there.', [('idea', 'Widgets while you play'), ('idea', 'Compiling remotely'), ('idea', 'Yours')])]))
VOW = dict(fr=['Code ouvert, à vie', 'Aucune fonction payante', 'Aucune donnée collectée'], en=['Open source, for life', 'No paid feature', 'No data collected'])
def route(l, nxt):
    t = R[l]; out = ''
    pc = newest('windows') or newest('linux')
    for k, (i, n, w, d, st) in enumerate(t['stops']):
        if i == 'windows' and pc:
            w = pc['v']
        ok = sum(s == 'ok' for s, _ in st); steps = ''.join(f'<li class="s-{s}"><i aria-hidden="true"></i><span>{x}<span class="sr"> ({t["st"][s]})</span></span></li>' for s, x in st)
        out += f'<li class="stop" data-s="{"".join(dict(ok="o", now="n", next="x", idea="i")[s] for s, _ in st)}"><button id="route-{i}" aria-expanded="{"true" if k == 0 else "false"}" aria-controls="more-{i}"><strong>{n}</strong><em>{w}</em></button><div class="more" id="more-{i}"><div><p>{d}</p><ul class="todo">{steps}</ul>' + (f'<a class="link" href="{t["idea"][1]}">{t["idea"][0]}</a>' if i == 'nuage' else '') + '</div></div></li>'
    legend = ''.join(f'<li class="s-{s}"><i aria-hidden="true"></i>{x}</li>' for s, x in t['st'].items())
    return f'<section id="route" data-v="route" style="--n:{len(t["stops"])}"><div class="track"><div class="hold"><canvas aria-hidden="true"></canvas><div class="over"><div class="say"><h2>{t["h"]}</h2><p class="lead">{t["lead"]}</p></div><ul class="legend todo">{legend}</ul><ol class="stops" aria-label="{t["l"]}">{out}</ol></div></div></div><div class="sec after"><ul class="vow">{"".join(f"<li>{v}</li>" for v in VOW[l])}</ul>{nxt}</div></section>'

# ---------------------------------------------------------------- help, privacy, 404
PAGES = dict(
 aide=dict(fr=('Aide', 'Les réponses, sans détour.', [
   ('Oort NX, c’est quoi ?', ['Un lanceur : une seule bibliothèque pour tes jeux, pensée pour la manette. Il les range, il les lance, il compte le temps. Il ne contient aucun jeu.']),
   ('Est-ce que c’est gratuit ?', ['Oui, à vie. Le code est ouvert sous licence MIT, aucune fonction n’est payante et aucune n’est réservée.']),
   ('Fournit-il des jeux, des clés ou un firmware ?', ['Non, et il n’aide pas à en trouver. Pour compiler un jeu Switch, il te faut tes propres fichiers et tes propres clés, et le droit de t’en servir.']),
   ('macOS ou Windows me prévient. C’est normal ?', ['Oui, les versions ne sont pas encore signées par Apple ou Microsoft. Télécharge seulement depuis ce site, compare l’empreinte, puis suis la page Installer.']),
   ('Je viens de la 0.3.0. Est-ce que je perds quelque chose ?', ['Non. Au premier lancement, ta bibliothèque est copiée et vérifiée. L’ancienne reste intacte et la 0.3.0 l’ouvre toujours.']),
   ('Ma manette n’est pas reconnue', ['Branche-la avant d’ouvrir Oort, puis regarde Réglages › Manettes : chaque touche doit s’allumer. Sinon, dis-nous son modèle dans un signalement.']),
   ('Comment désinstaller ?', ['Mets l’app à la Corbeille. Tes jeux et tes sauvegardes ne bougent pas.']),
   ('J’ai trouvé un souci', [f'<a href="{REPO}/issues">Raconte-le sur GitHub</a> : ce que tu faisais, ce que tu as vu, ta version. Pour une faille, utilise <a href="{REPO}/security/advisories/new">le signalement privé</a>.'])]),
  en=('Help', 'Straight answers.', [
   ('What is Oort NX?', ['A launcher: one library for your games, made for the controller. It arranges them, starts them and counts the time. It contains no games.']),
   ('Is it free?', ['Yes, for life. The code is open under the MIT license, no feature is paid and none is locked.']),
   ('Does it provide games, keys or firmware?', ['No, and it does not help find any. Compiling a Switch game needs your own files and your own keys, and the right to use them.']),
   ('macOS or Windows warns me. Is that normal?', ['Yes, releases are not signed by Apple or Microsoft yet. Only download from this site, compare the checksum, then follow the Install page.']),
   ('I come from 0.3.0. Do I lose anything?', ['No. On first launch your library is copied and checked. The old one stays intact and 0.3.0 still opens it.']),
   ('My controller is not recognized', ['Plug it in before opening Oort, then look at Settings › Controllers: every button should light up. If not, tell us the model in a report.']),
   ('How do I uninstall?', ['Move the app to the Trash. Your games and saves stay put.']),
   ('I found a problem', [f'<a href="{REPO}/issues">Tell us on GitHub</a>: what you were doing, what you saw, your version. For a vulnerability, use <a href="{REPO}/security/advisories/new">private reporting</a>.'])])),
 confidentialite=dict(fr=('Confidentialité', 'Rien n’est collecté. Voici tout ce qui sort de ton appareil.', [
   ('Ce site', ['Ni cookie, ni mesure d’audience, ni police ou image venue d’ailleurs. Il est hébergé par GitHub, qui voit ton adresse IP comme tout hébergeur. Tes réglages de sons restent dans ton navigateur.']),
   ('L’app, d’elle-même', ['Elle peut demander à GitHub s’il existe une version plus récente, et chercher les images et informations de tes jeux chez les services que tu laisses actifs.']),
   ('L’app, si tu le demandes', ['Google Drive, les profils en ligne, les mods et les autres services ne se connectent que si tu les actives, avec ton propre compte. Tu peux les débrancher.']),
   ('Si tu donnes', ['Le paiement se passe chez la plateforme, jamais dans Oort.']),
   ('Tes clés', ['Elles ne quittent jamais ton ordinateur.']),
   ('Les apps de téléphone', ['Les premières alphas ne demandent aucun accès au réseau.'])]),
  en=('Privacy', 'Nothing is collected. Here is everything that leaves your device.', [
   ('This site', ['No cookies, no analytics, no font or image from elsewhere. It is hosted by GitHub, which sees your IP address as any host does. Your sound settings stay in your browser.']),
   ('The app, by itself', ['It may ask GitHub whether a newer release exists, and look for pictures and information about your games from the services you leave on.']),
   ('The app, if you ask', ['Google Drive, online profiles, mods and other services only connect if you turn them on, with your own account. You can unplug them.']),
   ('If you give', ['Payment happens on the platform, never in Oort.']),
   ('Your keys', ['They never leave your computer.']),
   ('The phone apps', ['The first alphas ask for no network access.'])])))
SLUG = dict(fr=dict(aide='aide', confidentialite='confidentialite'), en=dict(aide='help', confidentialite='privacy'))
FOOT = dict(fr=lambda r: [('Aide', r + 'aide/'), ('Confidentialité', r + 'confidentialite/'), ('Code source', REPO), ('Signaler un souci', REPO + '/issues'), ('Licence MIT', REPO + '/blob/main/LICENSE')],
            en=lambda r: [('Help', r + 'help/'), ('Privacy', r + 'privacy/'), ('Source code', REPO), ('Report a problem', REPO + '/issues'), ('MIT license', REPO + '/blob/main/LICENSE')])
N404 = dict(fr=('Perdu dans le nuage.', 'Cette page n’existe pas, ou plus.', 'Revenir au Soleil'), en=('Lost in the cloud.', 'This page does not exist, or no longer does.', 'Back to the Sun'))
