"""Render the published guide snapshot and its feature matrix."""
import html, json, re, struct
from pathlib import Path

S = Path(__file__).resolve().parent
e = html.escape
REPO = 'https://github.com/sofianbll/oort-nx'
GROUPS = [('begin', ('install*', 'first-launch')), ('games', ('add-*', 'play')), ('set', ('controls', 'settings*')),
          ('keep', ('cloud', 'saves', 'data')), ('care', ('updates', 'troubleshooting', 'uninstall'))]
START = [('install', ('install*',)), ('open', ('first-launch',)), ('add', ('add-*',)), ('play', ('play',)), ('hands', ('controls',))]
T = dict(
 fr=dict(slug='systemes', h='Les guides.', lead='Choisis ton système.', desc='Des guides courts pour Mac, Windows, Linux, Android et iPhone : une image par étape, et ce qui a été essayé.',
  pick='Ton système', here='Le tien', n=('un guide', '{} guides'), min='{} min', steps=('une étape', '{} étapes'),
  find='Chercher dans les guides', ph='Manette, Steam, sauvegarde…', hits=('un résultat', '{} résultats'), none='Rien pour « {} ».', nonep='Essaie un mot plus court, ou choisis un système.', fnhit='Fonction', sep=' : ',
  mx='Ce que fait chaque système', mxl='Une fonction par point, les mêmes à la même place.', mxd='Les {} fonctions d’Oort NX, système par système : ce qui marche, en partie, ou pas encore.', all='Tous', allp='{} fonctions', mxh='Choisis un système pour lire le détail.', feat='Fonction', legend='Légende',
   begin='Je débute', beginp='Dans l’ordre, jusqu’à ta première partie.', every='Tous les guides', needs='Il te faut {}.', cando='Ce qu’il sait faire', getit='Télécharger', others='Changer de système', apk='[Télécharge l’APK]({}) depuis ton appareil.',
  groups=dict(begin='Commencer', games='Tes jeux', set='À ta main', keep='Ce qui est à toi', care='Entretenir', more='Aussi'),
  start=dict(install='Installe-le', open='Ouvre-le', add='Ajoute un jeu', play='Joue', hands='Prends la main'), notyet='Pas encore possible',
  back='Les guides {}', backall='Tous les guides', share='Partager', shared='Adresse copiée', same='Le même guide ailleurs', old='Ce guide décrit la {}. La {} est sortie depuis.', oldl='Ce qui change',
  soon='Capture à venir', zoom='Agrandir : {}', proof='D’où ça vient', tried='Ce qui a été essayé', prev='Avant', next='Ensuite', close='Fermer', pn='Guides voisins', step='Étape {}',
  dock=('Pas à pas', 'Installer sur {}', 'Tous les guides {}', 'Je débute'), foot='Guides', help=('Par où commencer ?', 'Par <a href="../guides/">les guides</a> : ton système, une image par étape. Et <a href="../guides/systemes/">ce que fait chaque système</a>, fonction par fonction.'),
  hints=('Choisir', 'Retour', 'Guides'), stop='comment le la les l un une des de du d et à a au aux je j ma mon mes est ce c que qui pour avec dans sur'),
 en=dict(slug='systems', h='The guides.', lead='Choose your system.', desc='Short guides for Mac, Windows, Linux, Android and iPhone: a picture per step, and what has been tried.',
  pick='Your system', here='Yours', n=('one guide', '{} guides'), min='{} min', steps=('one step', '{} steps'),
  find='Search the guides', ph='Controller, Steam, saves…', hits=('one result', '{} results'), none='Nothing for “{}”.', nonep='Try a shorter word, or choose a system.', fnhit='Feature', sep=': ',
  mx='What each system does', mxl='One dot per feature, always in the same place.', mxd='The {} features of Oort NX, system by system: what works, partly works, or not yet.', all='All', allp='{} features', mxh='Choose a system to read the details.', feat='Feature', legend='Legend',
   begin='I’m new', beginp='In order, up to your first game.', every='Every guide', needs='You need {}.', cando='What it can do', getit='Download', others='Change system', apk='[Download the APK]({}) on your device.',
  groups=dict(begin='Getting started', games='Your games', set='Your way', keep='What is yours', care='Upkeep', more='Also'),
  start=dict(install='Install it', open='Open it', add='Add a game', play='Play', hands='Take over'), notyet='Not possible yet',
  back='{} guides', backall='Every guide', share='Share', shared='Address copied', same='The same guide elsewhere', old='This guide describes {}. {} is out since.', oldl='What changes',
  soon='Picture to come', zoom='Enlarge: {}', proof='Where this comes from', tried='What has been tried', prev='Before', next='Next', close='Close', pn='Neighboring guides', step='Step {}',
  dock=('Step by step', 'Install on {}', 'Every {} guide', 'I’m new'), foot='Guides', help=('Where do I start?', 'With <a href="../guides/">the guides</a>: your system, a picture per step. And <a href="../guides/systems/">what each system does</a>, feature by feature.'),
  hints=('Select', 'Back', 'Guides'), stop='how do to the a an of and i my is it what for with in on'))


def size(path):
    """Width and height of a WebP file."""
    b = path.read_bytes()[:30]
    if b[12:16] == b'VP8X': return 1 + int.from_bytes(b[24:27], 'little'), 1 + int.from_bytes(b[27:30], 'little')
    if b[12:16] == b'VP8L': n = struct.unpack('<I', b[21:25])[0]; return (n & 0x3fff) + 1, (n >> 14 & 0x3fff) + 1
    if b[12:16] == b'VP8 ': return tuple(x & 0x3fff for x in struct.unpack('<HH', b[26:30]))
    raise ValueError(f'{path} is not a WebP file')


# ---------------------------------------------------------------- words
D = json.loads((S / 'guides.json').read_text(encoding='utf-8'))
def of(l, p): return sorted((g for g in D['guides'][l] if g['system'] == p), key=lambda g: g['order'])
def fits(topic, wanted): return any(topic.startswith(w[:-1]) if w.endswith('*') else topic == w for w in wanted)
def many(pair, n): return pair[0] if n == 1 else pair[1].format(n)
def closed(g): return all(s['id'] == 'not-yet' for s in g['steps'])
def plain(s): return re.sub(r'\s+', ' ', re.sub(r'\|[\s:|-]*\n?', ' ', re.sub(r'\[([^\]]+)\]\([^)]*\)', r'\1', s)).replace('**', '').replace('`', '')).strip()
def inline(s):
    def link(m):
        u = m[2]
        if not u.startswith('https://'): u = '../' + re.sub(r'\.md(?=#|$)', '/', u)
        return f'<a href="{u}">{m[1]}</a>'
    s = re.sub(r'`([^`]+)`', r'<code>\1</code>', e(s, quote=False)); s = re.sub(r'\*\*([^*]+)\*\*', r'<strong>\1</strong>', s)
    return re.sub(r'\[([^\]]+)\]\(([^)\s]+)\)', link, s)
def prose(s):
    out = []
    for block in re.split(r'\n\s*\n', s.strip()):
        rows = block.strip().split('\n')
        if rows[0].startswith('|'):
            cells = [[inline(c.strip()) for c in r.strip().strip('|').split('|')] for r in rows if not re.fullmatch(r'[|\s:-]+', r)]
            head = cells[0]
            out.append('<table class="touches" role="table"><thead role="rowgroup"><tr role="row">' + ''.join(f'<th role="columnheader" scope="col">{c}</th>' for c in head) + '</tr></thead><tbody role="rowgroup">'
              + ''.join('<tr role="row">' + f'<th role="rowheader" scope="row">{r[0]}</th>' + ''.join(f'<td role="cell" data-l="{re.sub("<[^>]+>", "", h)}">{c}</td>' for h, c in zip(head[1:], r[1:])) + '</tr>' for r in cells[1:]) + '</tbody></table>')
        elif all(r.startswith('- ') for r in rows): out.append('<ul class="puces">' + ''.join(f'<li>{inline(r[2:])}</li>' for r in rows) + '</ul>')
        else: out.append(f'<p>{inline(" ".join(rows))}</p>')
    return ''.join(out)
def proof(x):
    m = re.fullmatch(r'([0-9a-f]{8}):(\S+)', x)
    u, n = (x, re.sub(r'^https://', '', x).rstrip('/')) if x.startswith('https://') else (f'{REPO}/blob/{m[1]}/{m[2]}', m[2]) if m else (f'{REPO}/blob/main/{x}', x)
    return f'<li><a href="{e(u)}">{e(n)}</a></li>'
def known(l, state, proofs):
    label = D['matrix']['tried'][state][l]; label = label[0].upper() + label[1:]
    return f'<details class="etat"><summary><i class="su {state}" aria-hidden="true"></i><span>{e(label)}</span><span class="sr"> : {T[l]["proof"]}</span></summary><ul>{"".join(proof(x) for x in proofs)}</ul></details>'
def best(f, p): return f['systems'][p]['state'] if p else min((c['state'] for c in f['systems'].values()), key=['yes', 'partly', 'not-yet', 'na'].index)
def dots(p=''):
    """The system's features as dots, always in the same order. Without a system: the best of them all."""
    F = D['matrix']['features']; w = 15; out = ''
    for i, f in enumerate(F):
        s, x, y = best(f, p), i % w * 10 + 5, i // w * 10 + 5
        out += f'<circle class="{s}" cx="{x}" cy="{y}" r="{3.4 if s == "yes" else 2.8}"/>' + (f'<path d="M{x} {y - 3.4}a3.4 3.4 0 0 0 0 6.8z"/>' if s == 'partly' else '')
    return f'<svg class="points" viewBox="0 0 {w * 10} {-(-len(F) // w) * 10}" aria-hidden="true">{out}</svg>'
def works(l, p): return ', '.join(f'{n} {D["matrix"]["states"][s][l]}' for s in ('yes', 'partly') if (n := sum(f['systems'][p]['state'] == s for f in D['matrix']['features'])))
def title(s): return s.rstrip('.')


# ---------------------------------------------------------------- what build.py already draws, plus the links
def plug(C):
    """Connect the guides to the site and follow the published Android installer."""
    if not D: return
    android = C.newest('android')
    for l, t in T.items():
        g = next((g for g in of(l, 'android') if g['topic'] == 'install'), None)
        if g and android and android.get('upgrade') and C.key(android['v']) >= C.key(g['version']):
            f = next(f for f in android['files'] if f['p'] == 'android')
            release = f'https://github.com/{android["repo"]}/releases/tag/{android["tag"]}'
            g['version'] = android['v']
            steps = {s['id']: s for s in g['steps']}
            steps['download']['text'] = f'{t["apk"].format(C.asset(android, f))} {android["upgrade"][l]}'
            steps['key']['text'] = android['install'][l]
            for s in ('download', 'allow', 'key'):
                steps[s]['proofs'] = [*(p for p in steps[s]['proofs'] if not p.startswith(f'{REPO}/releases/tag/')), release]
        foot = C.FOOT[l]; C.FOOT[l] = (lambda f, w: lambda r: [(w, r + 'guides/')] + f(r))(foot, t['foot'])
        C.PAGES['aide'][l][2].insert(1, (t['help'][0], [t['help'][1]]))
    was = C.installer
    def installer(l):
        t, parts = T[l], re.split(r'(?=<div class="dpanel")', was(l)); out = parts[:1]
        assert len(parts) > 1, 'no panel in Install'
        for part in parts[1:]:
            p = re.search(r'data-p="(\w+)"', part)[1]; G = of(l, p); n = C.PN[l][p]
            if G:
                i = part.rindex('</div>'); a, b, c, d = t['dock']
                part = part[:i] + f'<nav class="pn" aria-label="{t["foot"]}"><a href="guides/{p}/{G[0]["topic"]}/"><em>{a}</em><strong>{b.format(n)}</strong><span>{many(t["steps"], len(G[0]["steps"]))}, {t["min"].format(G[0]["minutes"])}</span></a><a href="guides/{p}/"><em>{d}</em><strong>{c.format(n)}</strong><span>{many(t["n"], len(G))}</span></a></nav>' + part[i:]
            out.append(part)
        s = ''.join(out); i = s.rindex('</section>')
        return s[:i] + f'<p class="gh"><a class="link" href="guides/{t["slug"]}/">{t["mx"]}</a></p>' + s[i:]
    C.installer = installer


# ---------------------------------------------------------------- the pages
SEARCH = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><circle cx="10.500" cy="10.500" r="6"/><path d="m15 15 5 5"/></svg>'
SHARE = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 14V3.500M8 7l4-3.500L16 7M6 11.500v8h12v-8"/></svg>'
BIG = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M14 4h6v6M20 4l-7 7M10 20H4v-6M4 20l7-7"/></svg>'

def search(l, up, p=''):
    t = T[l]
    return f'<form class="cherche" role="search" hidden data-index="{up}index.json" data-up="{up}" data-sys="{p}" data-stop="{t["stop"]}" data-none="{t["none"]}" data-hits="{t["hits"][0]}|{t["hits"][1]}" data-fn="{t["fnhit"]}" data-sep="{t["sep"]}" data-mx="{t["slug"]}"><label>{SEARCH}<span class="sr">{t["find"]}</span><input type="search" name="q" autocomplete="off" autocapitalize="off" spellcheck="false" enterkeyhint="search" placeholder="{t["ph"]}"></label><p class="sr" role="status"></p><ol class="trouve"></ol><p class="rien quiet" hidden>{t["nonep"]}</p></form>'

def tile(C, l, p, inner, tag='a', attrs=''):
    return f'<{tag} class="sys" data-p="{p}" data-here="{T[l]["here"]}" {attrs}><span class="nom">{C.PIC[p]}<strong>{C.PN[l][p]}</strong></span>{dots(p)}<span class="dit">{inner}</span></{tag}>'

def hub(C, l):
    t, M = T[l], D['matrix']
    tiles = ''.join('<li>' + tile(C, l, p, f'{many(t["n"], len(of(l, p)))}<span>{M["systems"][p]["version"]}</span>', attrs=f'href="{p}/"') + '</li>' for p in C.ORDER if p in M['systems'])
    return f'<article class="one sec txt guides"><div class="say"><h1>{t["h"]}</h1><p class="lead">{t["lead"]}</p></div>{search(l, "")}<div class="fouille"><ul class="systs" aria-label="{t["pick"]}">{tiles}</ul><nav class="pn"><a href="{t["slug"]}/"><em>{t["allp"].format(len(M["features"]))}</em><strong>{t["mx"]}</strong><span>{t["mxl"]}</span></a></nav></div></article>'

def row(l, g, up):
    t = T[l]
    return f'<li><a class="ligne" href="{up}{g["topic"]}/"><strong>{e(g["title"])}</strong><span>{t["notyet"] if closed(g) else t["min"].format(g["minutes"])}</span></a></li>'

def system(C, l, p):
    t, M, G = T[l], D['matrix']['systems'][p], of(l, p); n = C.PN[l][p]
    other = ''.join(f'<a href="../{q}/"{" aria-current=page" if q == p else ""}>{C.PIC[q]}{C.PN[l][q]}</a>' for q in C.ORDER if q in D['matrix']['systems'])
    begin = ''
    for i, (k, w) in enumerate(START):
        own = [g for g in G if fits(g['topic'], w) and not closed(g)]
        if own: begin += f'<li><h3>{t["start"][k]}</h3><ul>{"".join(row(l, g, "") for g in own)}</ul></li>'
    left, groups = list(G), ''
    for k, w in GROUPS + [('more', ('*',))]:
        own = [g for g in left if fits(g['topic'], w)]; left = [g for g in left if g not in own]
        if own: groups += f'<section><h3>{t["groups"][k]}</h3><ul>{"".join(row(l, g, "") for g in own)}</ul></section>'
    return f'<article class="one sec txt guides" data-sys="{p}"><a class="back" href="../">{t["backall"]}</a><div class="say"><h1>{n}</h1><p class="lead">{t["needs"].format(e(M["needs"][l]))}</p><p class="meta"><a href="{e(M["release"])}">{M["version"]}</a><span>{many(t["n"], len(G))}</span></p></div><nav class="chips" aria-label="{t["others"]}">{other}</nav>{search(l, "../", p)}<div class="fouille"><section class="bloc"><header class="chap"><h2>{t["begin"]}</h2><p>{t["beginp"]}</p></header><ol class="debut">{begin}</ol></section><section class="bloc"><header class="chap"><h2>{t["every"]}</h2></header><div class="rayons">{groups}</div></section><nav class="pn"><a href="../{t["slug"]}/#{p}"><em>{t["allp"].format(len(D["matrix"]["features"]))}</em><strong>{t["cando"]}</strong><span>{works(l, p)}</span></a><a href="../../#installer"><em>{n}</em><strong>{t["getit"]}</strong><span>{M["version"]}</span></a></nav></div></article>'

def guide(C, l, g, root, media):
    t, p = T[l], g['system']; n = C.PN[l][p]; G = of(l, p); at = [x['topic'] for x in G].index(g['topic']); steps = ''
    for i, s in enumerate(g['steps'], 1):
        if s['image']:
            w, h = size(media / s['image']); src = f'{root}guides/media/{s["image"]}'
            kind = ' haute' if h > w * 1.2 else ' bande' if w > h * 4 else ''
            fig = f'<figure class="vue{kind}"><a href="{src}" aria-label="{e(t["zoom"].format(s["alt"]))}" data-n="{i}" data-t="{e(s["title"])}"><img src="{src}" alt="{e(s["alt"])}" width="{w}" height="{h}" decoding="async" {"fetchpriority=high" if i == 1 else "loading=lazy"}><span aria-hidden="true">{BIG}</span></a></figure>'
        else: fig = f'<div class="avenir"><p>{t["soon"]}</p><p>{e(s["why"])}</p></div>'
        steps += f'<li id="{s["id"]}"><a class="num" href="#{s["id"]}" aria-label="{t["step"].format(i)}">{i}</a><div class="dire"><h2>{e(s["title"])}</h2>{prose(s["text"])}{known(l, s["state"], s["proofs"])}</div>{fig}</li>'
    same = [q for q in C.ORDER if q != p and any(x['topic'] == g['topic'] for x in of(l, q))]
    same = f'<nav class="chips" aria-label="{t["same"]}"><span>{t["same"]}</span>' + ''.join(f'<a href="../../{q}/{g["topic"]}/">{C.PIC[q]}{C.PN[l][q]}</a>' for q in same) + '</nav>' if same else ''
    new = C.newest(p); old = f'<p class="ancien"><span>{t["old"].format(g["version"], new["v"])}</span> <a href="../../../versions/{new["slug"]}/">{t["oldl"]}</a></p>' if new and C.key(new['v']) > C.key(g['version']) else ''
    pn = ''.join(f'<a class="{c}" rel="{c2}" href="../{x["topic"]}/"><em>{w}</em><strong>{e(x["title"])}</strong></a>' if x else '<span></span>' for c, c2, w, x in (('pv', 'prev', t['prev'], G[at - 1] if at else None), ('nv', 'next', t['next'], G[at + 1] if at + 1 < len(G) else None)))
    return f'<article class="one sec txt guides guide" data-sys="{p}"><a class="back" href="../">{t["back"].format(n)}</a><div class="say"><h1>{e(g["title"])}</h1><p class="meta"><span class="plat">{C.PIC[p]}{n}</span><span>{g["version"]}</span><span>{many(t["steps"], len(g["steps"]))}</span><span>{t["min"].format(g["minutes"])}</span><button class="sha" id="partage" data-done="{t["shared"]}" hidden>{SHARE}<span>{t["share"]}</span></button></p>{old}</div><ol class="etapes">{steps}</ol><details class="fold"><summary>{t["tried"]}<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg></summary><div><p>{inline(g["tried"])}</p></div></details>{same}<nav class="pn" aria-label="{t["pn"]}">{pn}</nav></article>'

def matrix(C, l):
    t, M = T[l], D['matrix']; sy = [p for p in C.ORDER if p in M['systems']]; W = len(sy) + 1
    opt = f'<label class="sys tous"><input type="radio" name="m" id="m-tous" value="" checked><span class="nom"><strong>{t["all"]}</strong></span>{dots()}<span class="dit">{t["allp"].format(len(M["features"]))}</span></label>'
    opt += ''.join(tile(C, l, p, f'{works(l, p)}<span>{M["systems"][p]["version"]}</span>', 'label').replace('<span class="nom">', f'<input type="radio" name="m" id="m-{p}" value="{p}"><span class="nom">', 1) for p in sy)
    body = ''
    for k, g in M['groups'].items():
        rows = ''
        for f in (f for f in M['features'] if f['group'] == k):
            cells = ''
            for p in sy:
                c = f['systems'][p]; s = c['state']; note = (c.get('note') or {}).get(l, '')
                cells += f'<td role="cell" data-s="{p}" class="{s}"><span class="ico" aria-hidden="true">{C.PIC[p]}</span><span class="oui"><i class="pt {s}" aria-hidden="true"></i><span class="lab">{M["states"][s][l]}</span></span>' + (f'<span class="note">{e(note)}</span>' if note else '') + (known(l, c['tried'], c.get('proof') or []) if c.get('tried') else '') + '</td>'
            rows += f'<tr role="row" id="f-{f["id"]}"><th role="rowheader" scope="row"><strong>{e(f["name"][l])}</strong><span>{e(f["text"][l])}</span></th>{cells}</tr>'
        body += f'<tbody role="rowgroup"><tr role="row" class="grp2"><th role="rowheader" scope="rowgroup" colspan="{W}"><h2>{e(g[l])}</h2></th></tr>{rows}</tbody>'
    head = ''.join(f'<th role="columnheader" scope="col" data-s="{p}"><span>{C.PIC[p]}{C.PN[l][p]}</span></th>' for p in sy)
    legend = ''.join(f'<li><i class="pt {s}" aria-hidden="true"></i>{x[l]}</li>' for s, x in M['states'].items())
    return f'<article class="one sec txt guides matrice"><a class="back" href="../">{t["backall"]}</a><div class="say"><h1>{t["mx"]}</h1><p class="lead">{t["mxl"]}</p></div><fieldset class="systs"><legend class="sr">{t["pick"]}</legend>{opt}</fieldset><div class="cle"><ul aria-label="{t["legend"]}">{legend}</ul><p class="quiet">{t["mxh"]}</p></div><table class="mx" role="table"><thead role="rowgroup"><tr role="row"><th role="columnheader" scope="col"><span class="sr">{t["feat"]}</span></th>{head}</tr></thead>{body}</table></article>'

def index(C, l):
    """What the search reads, in one small file."""
    sy = list(D['matrix']['systems'])
    return json.dumps(dict(s=[[p, C.PN[l][p]] for p in sy], g=[[sy.index(g['system']), g['topic'], g['title'], [[s['id'], s['title'], plain(s['text']), s['alt'] or s['why']] for s in g['steps']]] for p in sy for g in of(l, p)],
        f=[[f['id'], f['name'][l], f['text'][l], ' '.join(dict.fromkeys(c['note'][l] for c in f['systems'].values() if c.get('note')))] for f in D['matrix']['features']]), ensure_ascii=False, separators=(',', ':'))

def pages(C, shell, put, langs, R):
    for f in ('guides.css', 'guides.js'): (R / f).write_text((S / f).read_text())
    for l in langs:
        t, pre = T[l], '' if l == 'fr' else 'en/'; h = t['hints']
        hints = f'<div class="hints" aria-hidden="true"><span><b>A</b>{h[0]}</span><span><b>B</b>{h[1]}</span><span><b>L</b><b>R</b>{h[2]}</span></div>'
        def draw(path, depth, title, desc, main, alt=None):
            root = '../' * depth + ('' if l == 'fr' else '../')
            s = shell(l, depth, path, e(title), e(desc), main, alt or {k: path for k in langs}, 'installer')
            s = s.replace('</head>', f'<link rel="stylesheet" href="{root}guides.css"></head>', 1).replace('</body>', f'{hints}<script src="{root}guides.js" data-close="{t["close"]}" data-prev="{t["prev"]}" data-next="{t["next"]}" defer></script></body>', 1)
            put(pre + path + 'index.html', s)
        M = D['matrix']; draw('guides/', 1, title(t['h']), t['desc'], hub(C, l))
        draw(f'guides/{t["slug"]}/', 2, t['mx'], t['mxd'].format(len(M['features'])), matrix(C, l), {k: f'guides/{T[k]["slug"]}/' for k in langs})
        for p in M['systems']:
            n = C.PN[l][p]; draw(f'guides/{p}/', 2, f'{t["foot"]} {n}' if l == 'fr' else f'{n} guides', f'{t["beginp"]} {t["needs"].format(M["systems"][p]["needs"][l])}', system(C, l, p))
            for g in of(l, p):
                root = '../../../' + ('' if l == 'fr' else '../')
                draw(f'guides/{p}/{g["topic"]}/', 3, f'{g["title"]} ({n})', f'{g["title"]}, {n} {g["version"]} : {many(t["steps"], len(g["steps"]))}, {t["min"].format(g["minutes"])}.'.replace(' :', ':' if l == 'en' else ' :'), guide(C, l, g, root, R / 'guides/media'))
        put(pre + 'guides/index.json', index(C, l))
