// What the pages need besides the guides: the feature matrix (docs/features.json), the app version (VERSION)
// and the few words the site itself writes. The guides' own words stay in docs/guides.
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { getCollection, type CollectionEntry } from 'astro:content';

// `npm run build` runs in site/docs: the repository is two folders up.
const ROOT = resolve(process.cwd(), '../..');

export type Lang = 'fr' | 'en';
export type System = 'mac' | 'windows' | 'linux' | 'android' | 'ios';
export type Guide = CollectionEntry<'docs'>;
type Words = { fr: string; en: string };

export const SYSTEMS: System[] = ['mac', 'windows', 'linux', 'android', 'ios'];
export const REPO = 'https://github.com/sofianbll/oort-nx';
export const VERSION = readFileSync(resolve(ROOT, 'VERSION'), 'utf8').trim();
export const matrix = JSON.parse(readFileSync(resolve(ROOT, 'docs/features.json'), 'utf8')) as {
	states: Record<string, Words>;
	tried: Record<string, Words>;
	systems: Record<System, { name: Words; version: string; commit: string; needs: Words; release: string }>;
	groups: Record<string, Words>;
	features: {
		id: string;
		group: string;
		name: Words;
		text: Words;
		systems: Record<System, { state: string; tried?: string; note?: Words }>;
	}[];
};

/** A system's version; "release" means the VERSION file, the line Mac, Windows and Linux share. */
export function systemVersion(system: System) {
	const version = matrix.systems[system].version;
	return version === 'release' ? VERSION : version;
}

/** The version a guide describes: its own header, or its system's. */
export function guideVersion(guide: Guide) {
	return guide.data.version ?? systemVersion(guide.data.system);
}

/** The newest version a system has, when the site can know it: the shared desktop line is VERSION. */
export function newest(system: System) {
	return ['mac', 'windows', 'linux'].includes(system) ? VERSION : systemVersion(system);
}

function parts(version: string) {
	const [core, pre = ''] = version.split('-');
	return { core: core.split('.').map(Number), pre };
}

/** Negative when a is older than b (semver order, enough for x.y.z and x.y.z-alpha.n). */
export function compareVersions(a: string, b: string) {
	const x = parts(a), y = parts(b);
	for (let i = 0; i < 3; i++) if (x.core[i] !== y.core[i]) return x.core[i] - y.core[i];
	if (x.pre === y.pre) return 0;
	if (!x.pre) return 1;
	if (!y.pre) return -1;
	return x.pre.localeCompare(y.pre, 'en', { numeric: true });
}

export const langOf = (locale: string | undefined): Lang => (locale === 'en' ? 'en' : 'fr');
/** An address of the public site in a language: home('fr', 'guides/') is /guides/, in English /en/guides/. */
export const href = (lang: Lang, path = '') => (lang === 'fr' ? '/' : '/en/') + path;
export const systemName = (lang: Lang, system: System) => matrix.systems[system].name[lang];

let cache: Promise<Guide[]> | undefined;
/** Every guide in one language, in each system's order. */
export async function guides(lang: Lang) {
	cache ??= getCollection('docs');
	const all = await cache;
	return all
		.filter((g) => (lang === 'en') === g.id.startsWith('en/'))
		.sort((a, b) => SYSTEMS.indexOf(a.data.system) - SYSTEMS.indexOf(b.data.system) || a.data.order - b.data.order);
}

export const guideHref = (lang: Lang, g: Guide) => href(lang, `guides/${g.data.system}/${g.data.topic}/`);

// Topic families, in the order a player meets them. A topic not listed lands in "more".
export const GROUPS: [string, (t: string) => boolean][] = [
	['begin', (t) => t.startsWith('install') || t === 'first-launch'],
	['games', (t) => t.startsWith('add-') || t === 'play'],
	['set', (t) => t === 'controls' || t.startsWith('settings')],
	['keep', (t) => ['cloud', 'saves', 'data'].includes(t)],
	['care', (t) => ['updates', 'troubleshooting', 'uninstall'].includes(t)],
];

/** The first four guides of a system, in the order of a first evening: install, open, add a game, play. */
export function firstSteps(list: Guide[]) {
	const pick = (test: (t: string) => boolean) => list.find((g) => test(g.data.topic));
	return [pick((t) => t === 'install'), pick((t) => t === 'first-launch'), pick((t) => t.startsWith('add-')), pick((t) => t === 'play')]
		.filter((g): g is Guide => Boolean(g));
}

export const words = {
	fr: {
		guides: 'Les guides',
		guidesLead: 'Choisis ton système. Une image par étape, et ce qui a été essayé.',
		systems: 'Systèmes',
		matrix: 'Ce que fait chaque système',
		matrixSlug: 'systemes',
		matrixLead: 'Les fonctions d’Oort NX, système par système : ce qui marche, en partie, ou pas encore.',
		feature: 'Fonction',
		guideCount: (n: number) => (n === 1 ? 'un guide' : `${n} guides`),
		minutes: (n: number) => `${n} min`,
		description: (title: string, system: string) => `${title}. Guide d’Oort NX pour ${system}, étape par étape.`,
		needs: (what: string) => `Il te faut ${what}.`,
		start: 'Je débute',
		startLead: 'Dans l’ordre, jusqu’à ta première partie.',
		every: 'Tous les guides',
		groups: { begin: 'Commencer', games: 'Tes jeux', set: 'À ta main', keep: 'Ce qui est à toi', care: 'Entretenir', more: 'Aussi' } as Record<string, string>,
		otherSystems: 'Autres systèmes',
		alsoOn: 'Voir le guide pour',
		tried: 'Ce qui a été essayé',
		version: 'Version décrite',
		captures: 'Captures d’écran',
		captureNotes: {
			mac: 'Les captures illustrent la 0.6.2 ou des essais antérieurs. Les libellés et les réglages peuvent différer.',
			windows: 'Les captures illustrent la 0.6.2 ou des essais antérieurs. Les libellés et les réglages peuvent différer.',
			linux: 'Les captures illustrent la 0.6.2 ou des essais antérieurs, parfois sous Windows comme indiqué.',
			android: 'Les captures illustrent la 0.1.0-alpha.2 ou des essais antérieurs.',
			ios: 'Les captures proviennent du simulateur de la 0.1.0-alpha.1.',
		},
		macAboutCapture: 'La capture d’Informations montre une copie de développement sans numéro de version, limitée aux vérifications manuelles.',
		outdated: (old: string, now: string) => `Ce guide décrit la ${old}. La ${now} est sortie depuis.`,
		whatChanged: 'Ce qui change',
		proofs: 'D’où ça vient',
		download: 'Télécharger',
		guideLabel: 'Guide',
		release: 'Notes de version',
	},
	en: {
		guides: 'The guides',
		guidesLead: 'Choose your system for step-by-step guides with pictures and notes on what we tested.',
		systems: 'Systems',
		matrix: 'What each system does',
		matrixSlug: 'systems',
		matrixLead: 'See what Oort NX can do on each system, including features with partial or no support.',
		feature: 'Feature',
		guideCount: (n: number) => (n === 1 ? 'one guide' : `${n} guides`),
		minutes: (n: number) => `${n} min`,
		description: (title: string, system: string) => `${title}. Oort NX guide for ${system}, step by step.`,
		needs: (what: string) => `You need ${what}.`,
		start: 'I’m new',
		startLead: 'Follow these guides in order to play your first game.',
		every: 'Every guide',
		groups: { begin: 'Getting started', games: 'Your games', set: 'Your way', keep: 'What is yours', care: 'Upkeep', more: 'Also' } as Record<string, string>,
		otherSystems: 'Other systems',
		alsoOn: 'See the guide for',
		tried: 'What has been tried',
		version: 'Version described',
		captures: 'Screenshots',
		captureNotes: {
			mac: 'The screenshots show 0.6.2 or earlier tests. Labels and settings may differ.',
			windows: 'The screenshots show 0.6.2 or earlier tests. Labels and settings may differ.',
			linux: 'The screenshots show 0.6.2 or earlier tests, sometimes on Windows as indicated.',
			android: 'The screenshots show 0.1.0-alpha.2 or earlier tests.',
			ios: 'The screenshots come from the 0.1.0-alpha.1 simulator.',
		},
		macAboutCapture: 'The About screenshot shows a development build with no version number and manual update checks only.',
		outdated: (old: string, now: string) => `This guide covers version ${old}. Version ${now} is now available.`,
		whatChanged: 'What changed',
		proofs: 'Where this comes from',
		download: 'Download',
		guideLabel: 'Guide',
		release: 'Release notes',
	},
};
