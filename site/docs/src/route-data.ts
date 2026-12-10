// The menu, the previous and next links and the edit link of every page, drawn from the guides themselves:
// on a guide or a system page, the guides of that system in their order, then the other systems;
// elsewhere, the systems. Each group stays two levels deep.
import { defineRouteMiddleware } from '@astrojs/starlight/route-data';
import { SYSTEMS, REPO, guides, guideHref, href, langOf, systemName, words, type System } from './data';

type Entry = { type: 'link'; label: string; href: string; isCurrent: boolean; badge: undefined; attrs: Record<string, string> }
	| { type: 'group'; label: string; entries: Entry[]; collapsed: boolean; badge: undefined };

const link = (label: string, to: string, here: string): Entry =>
	({ type: 'link', label, href: to, isCurrent: to === here, badge: undefined, attrs: {} });
const group = (label: string, entries: Entry[]): Entry => ({ type: 'group', label, entries, collapsed: false, badge: undefined });

export const onRequest = defineRouteMiddleware(async (context) => {
	const route = context.locals.starlightRoute;
	const lang = langOf(route.locale);
	const w = words[lang];
	const here = context.url.pathname.endsWith('/') ? context.url.pathname : `${context.url.pathname}/`;
	const all = await guides(lang);
	const system = (/\/guides\/(mac|windows|linux|android|ios)\//.exec(here)?.[1] ?? null) as System | null;

	const others = (but: System | null) => SYSTEMS.filter((s) => s !== but)
		.map((s) => link(systemName(lang, s), href(lang, `guides/${s}/`), here));
	const overview = [link(w.guides, href(lang, 'guides/'), here), link(w.matrix, href(lang, `guides/${w.matrixSlug}/`), here)];

	if (system) {
		const own = all.filter((g) => g.data.system === system);
		const pages = [link(w.every, href(lang, `guides/${system}/`), here), ...own.map((g) => link(g.data.title, guideHref(lang, g), here))];
		route.sidebar = [group(systemName(lang, system), pages), group(w.otherSystems, [...others(system), ...overview])];
		const at = pages.findIndex((p) => p.type === 'link' && p.isCurrent);
		route.pagination = {
			prev: at > 0 ? (pages[at - 1] as never) : undefined,
			next: at >= 0 && at + 1 < pages.length ? (pages[at + 1] as never) : undefined,
		};
	} else {
		route.sidebar = [group(w.systems, [...others(null), ...overview])];
		route.pagination = { prev: undefined, next: undefined };
	}
	route.sidebar = route.sidebar as never;

	// The tab and the search engines name the system too: "Installer" exists five times.
	const guide = all.find((g) => g.id === route.id);
	if (guide) {
		const name = systemName(lang, guide.data.system);
		const title = `${guide.data.title} · ${name}`;
		const description = w.description(guide.data.title, name);
		route.head = route.head.filter((tag) => tag.attrs?.name !== 'description' && tag.attrs?.property !== 'og:description');
		for (const tag of route.head) {
			if (tag.tag === 'title') tag.content = `${title} | ${route.siteTitle}`;
			if (tag.tag === 'meta' && tag.attrs?.property === 'og:title') tag.attrs.content = title;
		}
		route.head.push(
			{ tag: 'meta', attrs: { name: 'description', content: description }, content: '' },
			{ tag: 'meta', attrs: { property: 'og:description', content: description }, content: '' },
		);
	}

	// A guide is edited in docs/guides, not in this folder.
	const data = route.entry.data as { system?: string; topic?: string };
	if (data.system && data.topic && route.entry.filePath?.includes('docs/guides/')) {
		route.editUrl = new URL(`${REPO}/edit/main/docs/guides/${lang}/${data.system}/${data.topic}.md`);
	}
});
