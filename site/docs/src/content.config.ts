// The guides are read where they are written, in docs/guides of this repository: nothing is copied here.
// docs/guides/fr/mac/install.md is served at /guides/mac/install/ and docs/guides/en/mac/install.md at
// /en/guides/mac/install/, the addresses the site had before it was built with Starlight.
// docsLoader() only reads src/content/docs, so the collection uses Astro's glob() loader on that folder.
import { defineCollection } from 'astro:content';
import { glob } from 'astro/loaders';
import type { Loader } from 'astro/loaders';
import { z } from 'astro/zod';
import { i18nLoader } from '@astrojs/starlight/loaders';
import { docsSchema, i18nSchema } from '@astrojs/starlight/schema';

const NUMBERS = new Set(['order', 'minutes']);

/**
 * A guide's header is `key: value` lines, read as scripts/check_guides.py reads them: the value is everything after
 * the first ": ", so it may hold another ": ". It is rewritten as YAML before Astro reads it.
 */
export function headerAsYaml(contents: string) {
	const match = /^---\n([\s\S]*?)\n---\n/.exec(contents);
	if (!match) return contents;
	const lines = match[1].split('\n').map((line) => {
		const at = line.indexOf(': ');
		if (at < 0) return line;
		const key = line.slice(0, at), value = line.slice(at + 2).trim();
		return `${key}: ${NUMBERS.has(key) && /^\d+$/.test(value) ? value : JSON.stringify(value)}`;
	});
	return `---\n${lines.join('\n')}\n---\n${contents.slice(match[0].length)}`;
}

function guidesLoader(): Loader {
	const inner = glob({
		base: '../../docs/guides',
		pattern: '{fr,en}/*/*.md',
		generateId: ({ entry }) => {
			const [lang, system, file] = entry.split('/');
			const page = `guides/${system}/${file.replace(/\.md$/, '')}`;
			return lang === 'fr' ? page : `${lang}/${page}`;
		},
	});
	return {
		name: 'oort-guides',
		load: (context) => {
			const markdown = context.entryTypes.get('.md');
			if (!markdown) throw new Error('Astro has no Markdown entry type');
			const entryTypes = new Map(context.entryTypes);
			entryTypes.set('.md', { ...markdown, getEntryInfo: (info) => markdown.getEntryInfo({ ...info, contents: headerAsYaml(info.contents) }) });
			return inner.load({ ...context, entryTypes });
		},
	};
}

export const collections = {
	// The words of Starlight that have no French translation: the search window (src/content/i18n/fr.json).
	i18n: defineCollection({ loader: i18nLoader(), schema: i18nSchema() }),
	docs: defineCollection({
		loader: guidesLoader(),
		// The header of a guide is described in docs/guides/README.md; scripts/check_guides.py requires every field.
		// They are optional here because the site's own pages (src/pages) share this schema and have none of them.
		// A guide without `version` follows its system's version in docs/features.json.
		schema: docsSchema({
			extend: z.object({
				system: z.enum(['mac', 'windows', 'linux', 'android', 'ios']).optional(),
				topic: z.string().optional(),
				order: z.number().int().optional(),
				version: z.string().optional(),
				minutes: z.number().int().optional(),
				tried: z.string().optional(),
				captures: z.string().optional(),
			}),
		}),
	}),
};
