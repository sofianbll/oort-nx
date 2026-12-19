// The documentation of https://oortnx.app: the player guides of docs/guides, in French at /guides/ and in English
// at /en/guides/. The rest of the site (home, versions, help) is on the gh-pages branch; scripts/site_docs.py puts
// this build next to it. Build: `npm ci && npm run build` in this folder, Node 26.
import { defineConfig } from 'astro/config';
import { fileURLToPath } from 'node:url';
import starlight from '@astrojs/starlight';
import { satteri } from '@astrojs/markdown-satteri';
import guideSteps from './src/guide-steps.mjs';

const root = fileURLToPath(new URL('../..', import.meta.url));

// Runs before the page is drawn: the palette, the folded menu the reader chose, and the mirror of the site on
// GitHub Pages (sofianbll.github.io/oort-nx/), which serves these pages under another base: send it to oortnx.app.
const early = `
if (location.hostname.endsWith('github.io')) location.replace('https://oortnx.app' + location.pathname.replace(/^\\/oort-nx/, '') + location.search + location.hash);
document.documentElement.setAttribute('data-palette', 'oort');
document.documentElement.setAttribute('data-sb', localStorage.getItem('oort-sidebar') || 'on');
document.addEventListener('DOMContentLoaded', function () {
  document.querySelectorAll('button[data-open-modal]').forEach(function (b) {
    var t = (b.textContent || '').replace(/\\s+/g, ' ').trim(); if (t) b.setAttribute('aria-label', t);
  });
});`;

export default defineConfig({
	site: 'https://oortnx.app',
	trailingSlash: 'always',
	build: { format: 'directory' },
	// The systems page has one address per language; the other spelling leads to it.
	redirects: {
		'/guides/systems/': '/guides/systemes/',
		'/en/guides/systemes/': '/en/guides/systems/',
	},
	// Sätteri, Astro's own Markdown processor; Starlight adds its plugins after this one.
	markdown: { processor: satteri({ hastPlugins: [guideSteps({ root })] }) },
	integrations: [
		starlight({
			title: 'Oort NX',
			logo: { dark: './src/assets/glyphe.svg', light: './src/assets/glyphe-clair.svg', alt: '' },
			favicon: '/glyphe.svg',
			defaultLocale: 'root',
			locales: {
				root: { label: 'Français', lang: 'fr' },
				en: { label: 'English', lang: 'en' },
			},
			// Starlight's own Markdown features (heading anchors, asides) for files outside src/content/docs.
			markdown: { processedDirs: ['../../docs/guides'] },
			routeMiddleware: './src/route-data.ts',
			components: {
				PageTitle: './src/components/PageTitle.astro',
				SiteTitle: './src/components/SiteTitle.astro',
				SocialIcons: './src/components/SocialIcons.astro',
				Footer: './src/components/Footer.astro',
			},
			customCss: ['./src/styles/fonts.css', './src/styles/oort.css'],
			head: [
				{ tag: 'script', content: early },
				// The public site lists every page, these included, in its own sitemap.
				{ tag: 'link', attrs: { rel: 'sitemap', href: '/sitemap.xml' } },
				// The picture of a shared link: the public site's.
				{ tag: 'meta', attrs: { property: 'og:image', content: 'https://oortnx.app/partage.png' } },
			],
			social: [{ icon: 'github', label: 'GitHub', href: 'https://github.com/sofianbll/oort-nx' }],
			lastUpdated: false,
			pagination: true,
			// The site has its own 404 page.
			disable404Route: true,
		}),
	],
});
