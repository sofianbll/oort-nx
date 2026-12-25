// A Sätteri hast plugin (Astro's Markdown processor) that turns the body of a guide (docs/guides/README.md) into
// what a reader sees:
// - the `## Step` sections become one numbered list, each title keeping the step id as its anchor;
// - `<!-- step id state proofs -->` becomes a folded line under the step title, saying how the step is known,
//   with its proofs: a step only read in the code says so before its instructions;
// - `<!-- missing id: … -->` disappears: a picture still to take is tracked, not shown to the reader;
// - a link to another guide (`other.md`, `../windows/install.md#a`) leads to its page;
// - a table scrolls in a region the keyboard can reach.
// It runs before Starlight's heading anchors, which then wrap each title in place.
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const STEP = /^<!-- step (?<id>[a-z0-9-]+) (?<state>\S+) (?<proofs>[^>]+?) -->$/;
const MISSING = /^<!-- missing [a-z0-9-]+: [^>]+ -->$/;
const REPO = 'https://github.com/sofianbll/oort-nx';
const escape = (s) => s.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);
const raw = (value) => ({ type: 'raw', value });

/** Where a proof leads: a commit:path to that file at that commit, a path of the repository to main. */
export function proofLink(proof) {
	const commit = /^([0-9a-f]{8}):(\S+)$/.exec(proof);
	if (proof.startsWith('https://')) return { url: proof, label: proof.replace(/^https:\/\//, '').replace(/\/$/, '') };
	if (commit) return { url: `${REPO}/blob/${commit[1]}/${commit[2]}`, label: commit[2] };
	return { url: `${REPO}/blob/main/${proof}`, label: proof };
}

/** From /guides/<system>/<topic>/, `x.md` is ../x/ and `../other/x.md` is ../../other/x/. */
export function guideLink(url) {
	if (/^[a-z]+:|^#|^\//i.test(url)) return url;
	const [path, hash] = url.split('#');
	if (!path.endsWith('.md')) return url;
	return `../${path.replace(/\.md$/, '/')}${hash ? `#${hash}` : ''}`;
}

/** @param {{ root: string }} options the repository, for the labels of docs/features.json */
export default function guideSteps({ root }) {
	const tried = JSON.parse(readFileSync(resolve(root, 'docs/features.json'), 'utf8')).tried;
	const proofsWord = { fr: 'D’où ça vient', en: 'Where this comes from' };
	const tableWord = { fr: 'Tableau qui défile sur le côté', en: 'Table that scrolls sideways' };
	const guides = resolve(root, 'docs/guides') + '/';
	return ({ fileURL }) => {
		const path = fileURL && fileURLToPath(fileURL);
		const lang = path?.startsWith(guides) && /^(fr|en)\/[^/]+\/[^/]+\.md$/.exec(path.slice(guides.length))?.[1];
		if (!lang) return undefined;
		const known = (state, proofs) => {
			const label = tried[state]?.[lang] ?? state;
			const items = proofs.map(proofLink).map(({ url, label }) => `<li><a href="${escape(url)}">${escape(label)}</a></li>`).join('');
			return `<details class="known" data-state="${escape(state)}" data-pagefind-ignore><summary><span class="known-mark" aria-hidden="true"></span>`
				+ `<span>${escape(label[0].toUpperCase() + label.slice(1))}</span><span class="sr-only"> : ${proofsWord[lang]}</span></summary><ul>${items}</ul></details>`;
		};
		return {
			name: 'oort-guide-steps',
			element: [
				{
					filter: ['a'],
					visit(node, ctx) {
						const href = node.properties?.href;
						if (typeof href === 'string' && guideLink(href) !== href) ctx.setProperty(node, 'href', guideLink(href));
					},
				},
				{
					// A table wider than a phone scrolls in its own region, which the keyboard can reach (WCAG 2.1.1).
					filter: ['table'],
					visit(node, ctx) {
						ctx.wrapNode(node, { type: 'element', tagName: 'div', properties: { className: ['table-scroll'], tabIndex: 0, role: 'region', ariaLabel: tableWord[lang] }, children: [] });
					},
				},
			],
			after(tree, ctx) {
				const nodes = tree.children;
				const titles = nodes.filter((n) => n.type === 'element' && n.tagName === 'h2');
				if (!titles.length) return;
				let open = false;
				for (const [i, node] of nodes.entries()) {
					if (node.type === 'element' && node.tagName === 'h2') {
						// The step id is on the comment that follows the title.
						const mark = nodes.slice(i + 1).find((n) => n.type === 'raw' || (n.type === 'element'));
						const id = mark?.type === 'raw' ? STEP.exec(mark.value.trim())?.groups?.id : undefined;
						if (id) ctx.setProperty(node, 'id', id);
						ctx.insertBefore(node, raw(`${open ? '</li>' : '<ol class="oort-steps">'}<li>`));
						open = true;
					} else if (node.type === 'raw') {
						const value = node.value.trim();
						const step = STEP.exec(value);
						if (step) ctx.replaceNode(node, raw(known(step.groups.state, step.groups.proofs.split(/\s+/))));
						else if (MISSING.test(value)) ctx.removeNode(node);
					}
				}
				ctx.insertAfter(nodes.at(-1), raw('</li></ol>'));
			},
		};
	};
}
