#!/usr/bin/env python3
"""Add a stable release to the public site (the gh-pages branch) without regenerating anything else.

usage: site_release.py SITE_DIR vX.Y.Z [--repo owner/name] [--out FILE]

SITE_DIR is a checkout of gh-pages. The published, non-prerelease GitHub release gives the notes,
the files, their sizes and their SHA-256 digests. What changes:
- the "Latest" card becomes a past release; a card and a versions/X.Y.Z/ page (fr and en) are added;
- the current links, numbers, sizes and digests (home page, 404) move to the new version;
- the Atom feeds and the sitemap get the new entry.
The address (oortnx.app) and notices are refreshed outside the published guides, also when the site is on the tag already.
Nothing else. Stops with exit code 1 on any unexpected format, before the caller commits.
"""
import argparse, html, json, re, subprocess, sys
from pathlib import Path

from site_docs import owned

FR_MONTHS = ['janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août', 'septembre', 'octobre', 'novembre', 'décembre']
EN_MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
HEADINGS = {  # release section title -> site group
    'Nouveautés': 'new', 'Added': 'new',
    'Améliorations': 'better', 'Changed': 'better',
    'Correctifs': 'fixed', 'Fixed': 'fixed',
    'À savoir': 'know', 'Known limits': 'know',
    'Mise à jour à la main': 'hand', 'Update by hand': 'hand',  # shown in the open, above the changes
}
SUMMARY = {'En bref', 'In short'}  # the short summary at the top of each language, shown by the Mac update dialog
FOLD = {'fr': 'Pas encore essayé', 'en': 'Not tried yet'}
CHEVRON = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg>'


def die(msg):
    print('ERROR:', msg, file=sys.stderr)
    sys.exit(1)


def gh_json(path):
    out = subprocess.run(['gh', 'api', path], capture_output=True, text=True)
    if out.returncode:
        die(f'gh api {path}: {out.stderr.strip()}')
    return json.loads(out.stdout)


def plain(t):
    t = re.sub(r'\[([^\]]+)\]\([^)]+\)', r'\1', t)
    t = t.replace('**', '').replace('`', '')
    return html.escape(t.strip(), quote=True)


def parse_notes(body):
    """-> {'fr': {'new': [...], 'better': [...], 'fixed': [...], 'know': [...]}, 'en': {...}}"""
    body = re.sub(r'<!--.*?-->', '', body, flags=re.S)
    parts = re.split(r'^## (En français|In English)\s*$', body, flags=re.M)
    langs = {}
    for i in range(1, len(parts), 2):
        lang = 'fr' if parts[i] == 'En français' else 'en'
        cur, skip, sec = None, False, {'new': [], 'better': [], 'fixed': [], 'know': [], 'hand': []}
        for line in parts[i + 1].splitlines():
            m = re.match(r'^### (.+?)\s*$', line)
            if m:
                # The short summary ("En bref" / "In short") is what the Mac update dialog shows; the site lists
                # the same changes in full below it, so it is not read twice.
                skip = m.group(1) in SUMMARY
                if skip:
                    cur = None
                    continue
                if m.group(1) not in HEADINGS:
                    die(f'unknown release section: {m.group(1)!r}')
                cur = HEADINGS[m.group(1)]
            elif skip:
                if re.match(r'^\s+###\s', line):  # an indented title would be swallowed with the summary
                    die(f'indented section title after the summary: {line.strip()!r}')
                continue
            elif line.startswith('- ') and cur:
                sec[cur].append(plain(line[2:]))
            elif line.strip() and cur in ('know', 'hand'):
                sec[cur].append(plain(line))
            elif line.startswith('- '):
                die('bullet outside a section')
        langs[lang] = sec
    if set(langs) != {'fr', 'en'}:
        die('the release needs both « En français » and « In English » sections')
    count = {l: len(s['better']) + len(s['fixed']) + len(s['new']) for l, s in langs.items()}
    if count['fr'] != count['en']:
        die('French and English do not list the same number of changes')
    if not count['fr']:
        die('the release notes list no change')
    return langs


def notes_html(sec, labels, level, fold_label):
    out, i = '', 0
    for t in sec['hand']:  # who must act first: not folded, not among the changes
        linked = re.sub(r'(https://[^\s<]+?)([.,;:]?(?:\s|$))', r'<a href="\1">\1</a>\2', t)
        out += f'<p class="hand">{linked}</p>'
    for g in ('new', 'better', 'fixed'):
        if not sec[g]:
            continue
        lis = ''
        for t in sec[g]:
            lis += f'<li data-i="{i}"><i class="dot {g}" aria-hidden="true"></i><div><strong>{t}</strong></div></li>'
            i += 1
        out += f'<section class="grp"><h{level}>{labels[g]}</h{level}><ul class="chg">{lis}</ul></section>'
    if sec['know']:
        ps = ''.join(f'<p>{t}</p>' for t in sec['know'])
        out += f'<details class="fold"><summary>{fold_label}{CHEVRON}</summary><div>{ps}</div></details>'
    return out


def fmt_date(lang, d):
    y, m, day = map(int, d.split('-'))
    return f'{day} {FR_MONTHS[m - 1]} {y}' if lang == 'fr' else f'{EN_MONTHS[m - 1]} {day}, {y}'


class Ctx:
    pass


def make_bump(c):
    tok = re.compile(r'(?<![\d.])' + re.escape(c.old) + r'(?!\d|\.\d|-(?:alpha|beta|rc))')

    def bump(s, lang):
        s = tok.sub(c.new, s)
        for a, b in c.sha:
            s = s.replace(a, b)
        for osz, nsz in c.size:
            s = re.sub(rf'data-size="{osz}">(\d+)([,.])(\d+)',
                       lambda m: f'data-size="{nsz}">' + f'{nsz / 1e6:.2f}'.replace('.', m.group(2)), s)
        s = re.sub(r'(Oort-NX[^<"· ]*) · (\d+) (Mo|MB)',
                   lambda m: f'{m.group(1)} · {round(c.sizes[m.group(1)] / 1e6)} {m.group(3)}' if m.group(1) in c.sizes else m.group(0), s)
        s = re.sub(rf'(<p class="st">{re.escape(c.new)} · )[^<]*(</p>)', lambda m: m.group(1) + fmt_date(lang, c.date) + m.group(2), s)
        return s
    return bump


OLD_HOST, HOST = 'https://oortnx.web.app', 'https://oortnx.app'
TEXT = ('.html', '.js', '.json', '.xml', '.txt', '.webmanifest')
ANCIEN = re.compile(r'<p class="ancien"><span>([^<]*)</span>[^<]*<a [^>]*>[^<]*</a></p>')


def rehost(text):
    """The address the pages call themselves: canonical, og:url, alternates, feeds, sitemap, robots.txt."""
    return text.replace(OLD_HOST, HOST)


def drop_current_notice(text):
    """"This guide describes X. Y is out since" goes when X and Y are the same version: the guide follows the release."""
    def keep(m):
        return '' if len(set(re.findall(r'\d+\.\d+\.\d+(?:-(?:alpha|beta|rc)\.\d+)?', m.group(1)))) == 1 else m.group(0)
    return ANCIEN.sub(keep, text)


def finish(site, changed):
    """Refresh the address and notices without touching published guides (idempotent)."""
    for f in sorted(site.rglob('*')):
        rel_p = f.relative_to(site).as_posix()
        if not f.is_file() or rel_p.startswith('.git') or owned(rel_p) or f.suffix not in TEXT:
            continue
        t = f.read_text()
        u = drop_current_notice(rehost(t))
        if u != t:
            f.write_text(u)
            if rel_p not in changed and str(f) not in changed:
                changed.append(rel_p)


def card_labels(page):
    """The three group titles of a page. A release may leave a group out: take the newest card that has all three."""
    for card in re.findall(r'<article class="rel".*?</article>', page, re.S):
        h = re.findall(r'<section class="grp"><h4>([^<]*)</h4>', card)
        if len(h) == 3:
            return dict(zip(('new', 'better', 'fixed'), h))
    die('group labels not found in any release card')


def card_bounds(s, ver):
    i = s.index(f'<article class="rel" id="v-{ver}"')
    j = s.index('</article>', i) + len('</article>')
    return i, j


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('site'); ap.add_argument('tag', help='vX.Y.Z, or empty / latest for the latest stable release')
    ap.add_argument('--repo', default='sofianbll/oort-nx'); ap.add_argument('--out', help='file that receives tag=vX.Y.Z (GITHUB_OUTPUT)')
    a = ap.parse_args()
    site = Path(a.site)
    if a.tag in ('', 'latest'):
        a.tag = gh_json(f'repos/{a.repo}/releases/latest')['tag_name']
    if not re.fullmatch(r'v\d+\.\d+\.\d+', a.tag):
        die(f'expected a stable tag like vX.Y.Z, got {a.tag!r}')
    if a.out:
        with open(a.out, 'a') as f:
            f.write(f'tag={a.tag}\n')
    c = Ctx(); c.new = a.tag[1:]
    rel = gh_json(f'repos/{a.repo}/releases/tags/{a.tag}')
    if rel['draft'] or rel['prerelease']:
        die('the release is a draft or a prerelease: it does not become the latest')
    c.date = rel['published_at'][:10]
    idx = (site / 'index.html').read_text()
    m = re.search(r'<article class="rel" id="v-([^"]+)"[^>]*>(?:(?!</article>).)*?<span class="tag now">', idx, re.S)
    if not m:
        die('the "Latest" card was not found')
    c.old = m.group(1)
    if c.old == c.new:
        # The site is on this release already: only address and notice housekeeping remains.
        changed = []
        finish(site, changed)
        print('\n'.join(changed))
        print(f'OK : {c.new} kept, address and notices refreshed outside the guides')
        return
    if (site / 'versions' / c.new).exists():
        die(f'versions/{c.new} already exists')
    old_rel = gh_json(f'repos/{a.repo}/releases/tags/v{c.old}')
    # files: old name -> new name
    c.sha, c.size, c.sizes, files = [], [], {}, []
    new_assets = {x['name']: x for x in rel['assets']}
    for oa in old_rel['assets']:
        nn = oa['name'].replace(c.old, c.new)
        if nn not in new_assets:
            die(f'missing file in release {c.new}: {nn}')
        na = new_assets[nn]
        c.sha.append((oa['digest'].split(':')[1], na['digest'].split(':')[1]))
        c.size.append((oa['size'], na['size']))
        c.sizes[nn] = na['size']
    if len(new_assets) != len(old_rel['assets']):
        die('the two releases do not have the same number of files: check by hand')
    notes = parse_notes(rel['body'])
    bump = make_bump(c)
    changed = []

    for lang, base in (('fr', ''), ('en', 'en/')):
        p = site / base / 'index.html'
        s = p.read_text()
        i, j = card_bounds(s, c.old)
        oldcard = s[i:j]
        labels = card_labels(s)
        sec = notes[lang]
        n = sum(len(sec[g]) for g in ('new', 'better', 'fixed'))
        # --- new card
        nc = bump(oldcard, lang)
        nc = re.sub(r'<time datetime="[^"]*">[^<]*</time>', f'<time datetime="{c.date}">{fmt_date(lang, c.date)}</time>', nc, count=1)
        nc = re.sub(r'(<span>)(\d+)( [^<]+)(</span></p>)', lambda m: m.group(1) + str(n) + m.group(3) + m.group(4), nc, count=1)
        nc = re.sub(r'(<canvas class="emb" data-n=")[^"]*', lambda m: m.group(1) + ','.join(str(len(sec[g])) for g in ('new', 'better', 'fixed')), nc, count=1)
        card_notes_start = nc.index('<section class="grp">'); e = nc.index('<div class="files">')
        nc = nc[:card_notes_start] + notes_html(sec, labels, 4, FOLD[lang]) + nc[e:]
        # --- old card: no longer the latest
        oc = re.sub(r'<span class="tag now">[^<]*</span>', '', oldcard, count=1)
        rest = bump(s[:i], lang) + nc + oc + bump(s[j:], lang)
        p.write_text(rest); changed.append(str(p))
        # --- versions/OLD page: no longer the latest, link to the newer one
        po = site / base / 'versions' / c.old / 'index.html'
        so = po.read_text()
        so = re.sub(r'<span class="tag now">[^<]*</span>', '', so, count=1)
        pv = re.search(r'<nav class="pn">(.*?)</nav>', so, re.S)
        lbl = None
        for q in sorted((site / base / 'versions').glob('*/index.html')):
            lbl = re.search(r'class="nv" href="[^"]*"><em>([^<]*)</em>', q.read_text())
            if lbl:
                break
        if not lbl:
            die('the "Newer" label was not found')
        ttl = re.search(r'<p class="ttl">([^<]*)</p>', so).group(1)
        nv = f'<a class="nv" href="../{c.new}/"><em>{lbl.group(1)}</em><strong>{c.new}</strong><span>{ttl}</span></a>'
        if not pv.group(1).endswith('<span></span>'):
            die('unexpected navigation on the previous release page')
        so = so.replace(pv.group(0), '<nav class="pn">' + pv.group(1)[:-len('<span></span>')] + nv + '</nav>', 1)
        po.write_text(so); changed.append(str(po))
        # --- new versions/NEW page: a clone of the old page as git has it
        orig = subprocess.run(['git', '-C', str(site), 'show', f'HEAD:{(base + "versions/" + c.old + "/index.html")}'], capture_output=True, text=True).stdout
        if not orig:
            die('cannot read the original page (git show)')
        pg = bump(orig, lang)
        pg = re.sub(r'<time datetime="[^"]*">[^<]*</time>', f'<time datetime="{c.date}">{fmt_date(lang, c.date)}</time>', pg, count=1)
        pg = re.sub(r'(<span>)(\d+)( [^<]+)(</span></p>)', lambda m: m.group(1) + str(n) + m.group(3) + m.group(4), pg, count=1)
        pg = re.sub(r'(<canvas class="emb" data-n=")[^"]*', lambda m: m.group(1) + ','.join(str(len(sec[g])) for g in ('new', 'better', 'fixed')), pg, count=1)
        k = pg.index('<section class="grp">'); e = pg.index('<div class="files">')
        pg = pg[:k] + notes_html(sec, labels, 2, FOLD[lang]) + pg[e:]
        # navigation: the older one is the former latest
        pvl = re.search(r'<nav class="pn">.*?</nav>', pg, re.S)
        em = re.search(r'class="pv" href="[^"]*"><em>([^<]*)</em><strong>[^<]*</strong><span>([^<]*)</span>', pg)
        pg = pg.replace(pvl.group(0), f'<nav class="pn"><a class="pv" href="../{c.old}/"><em>{em.group(1)}</em><strong>{c.old}</strong><span>{em.group(2)}</span></a><span></span></nav>', 1)
        (site / base / 'versions' / c.new).mkdir(parents=True)
        (site / base / 'versions' / c.new / 'index.html').write_text(pg); changed.append(f'{base}versions/{c.new}/index.html')
        # --- Atom feed
        pf = site / base / 'feed.xml'
        fs = pf.read_text()
        ent = re.search(r'<entry>.*?</entry>', fs, re.S).group(0)
        content = nc[card_notes_start: nc.rindex('</div></div></article>') + len('</div>')]
        ne = bump(ent, lang)
        ne = re.sub(r'<updated>[^<]*</updated>', f'<updated>{c.date}T12:00:00Z</updated>', ne, count=1)
        ne = re.sub(r'(<content type="html">).*?(</content>)', lambda m: m.group(1) + html.escape(content) + m.group(2), ne, count=1, flags=re.S)
        fs = fs.replace(ent, ne + ent, 1)
        fs = re.sub(r'(<id>[^<]*</id>)<updated>[^<]*</updated>', lambda m: m.group(1) + f'<updated>{c.date}T12:00:00Z</updated>', fs, count=1)
        pf.write_text(fs); changed.append(str(pf))
    # --- sitemap
    ps = site / 'sitemap.xml'
    sm = ps.read_text()
    for u in re.findall(rf'<url><loc>[^<]*versions/{re.escape(c.old)}/</loc></url>', sm):
        sm = sm.replace(u, u.replace(f'versions/{c.old}/', f'versions/{c.new}/') + u, 1)
    ps.write_text(sm)
    # --- the rest, except paths already handled and files owned by the documentation
    tok = re.compile(r'(?<![\d.])' + re.escape(c.old) + r'(?!\d|\.\d|-(?:alpha|beta|rc))')
    done = {'index.html', 'en/index.html', 'sitemap.xml', 'feed.xml', 'en/feed.xml'}
    for f in sorted(site.rglob('*')):
        rel_p = f.relative_to(site).as_posix()
        if not f.is_file() or rel_p.startswith(('.git/', 'versions/', 'en/versions/')) or rel_p in done or f.suffix not in ('.html', '.js', '.json', '.xml', '.webmanifest'):
            continue
        if owned(rel_p):
            continue
        t = f.read_text()
        if tok.search(t):
            lang = 'en' if rel_p.startswith('en/') else 'fr'
            f.write_text(bump(t, lang)); changed.append(rel_p)
    finish(site, changed)
    print('\n'.join(changed))
    print(f'OK : {c.old} -> {c.new} ({c.date})')


if __name__ == '__main__':
    main()
