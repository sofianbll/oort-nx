# Writing rules for player guides

How a player guide is written, pictured and kept true. The format of the files is in [README.md](README.md). Each rule comes from a primary source read for this purpose: Diátaxis, the Google developer documentation style guide, the Microsoft Writing Style Guide, GOV.UK, WCAG 2.2 and Write the Docs. Where a source is in English, the rule is adapted to French and says so.

## A page

| Rule | Why |
|---|---|
| A page has one type: tutorial, how-to, reference or explanation. Never two. | Mixed pages are the first cause of unreadable docs (Diátaxis). |
| A how-to answers one goal of the player, not one function of the app. Its title says exactly what the page does. | The reader searches for a goal. |
| Troubleshooting is its own page, as a table of symptom and where to look. No catch-all FAQ. | Write the Docs. |
| One H1, no skipped level, no link or number in a title. A page of links alone is a landing page and nothing else. | Google, GitLab. |
| A subject that is not covered is said so. A page is complete or marked as partial. | An incomplete map that looks complete misleads (Write the Docs). |

## The words

| Rule | Example |
|---|---|
| One action per step, the verb first, a numbered list. Place before action. | « Dans **Réglages**, choisis **Manettes**. » |
| Action first, result after. An optional step starts with « Facultatif : ». | |
| Controls are named as the app writes them, in bold. Bold is used for nothing else. | |
| No « clique ». Use « sélectionne », « ouvre », « va dans ». Touch exists on iPhone and Android. | |
| No spatial direction (« à droite », « ci-dessous »). Name the element or show a picture. | |
| Sentences under 26 words, one idea a paragraph, the essential first. | |
| No « simplement », « facilement », « s'il te plaît », no exclamation mark. | |
| One word per concept, the one in [GLOSSARY.md](../../GLOSSARY.md). | |
| A link says where it leads. Never « cliquer ici ». | |
| A table needs three data points a row and a sentence before it. | |
| Bullets: lower case, no final full stop. Numbered steps keep theirs. | |
| Run the text through `unslop` before it is proposed. | |

## Pictures

- A picture earns its place by showing what words say badly. Never a picture of text or code.
- One system, one theme, one rendering for a whole series. Crop to the useful area.
- Invented games only. Hide any personal data with a fully opaque block, never a blur.
- Alt text of at most 155 characters, without « image de ». `alt=""` when the picture is decorative. Nothing essential lives in the picture alone.
- Name the version and the commit a picture comes from (see the table in [README.md](README.md)).

## Keeping it true

1. A page that is wrong is corrected or removed before anything else is written. Few true pages beat many stale ones (Write the Docs, Google).
2. A change to a screen updates its guide in the same change.
3. A step marked `code` is marked at the start of its procedure, not at the bottom of the page.
4. No page is renamed without a redirect.
5. Publish in small steps. An empty structure is not published.
