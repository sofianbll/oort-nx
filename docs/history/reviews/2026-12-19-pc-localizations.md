# PC catalogue review — 19 December 2026

The [source change](https://github.com/sofianbll/oort-nx/pull/53) at `17c5de23` supplies 167 PC-only entries in German, Spanish, Italian, Brazilian Portuguese and Simplified Chinese. All 835 draft translations are carried over as written, with `needs_review`. The other 24 PC entries, every English and French value, and all 3,658 shared entries stay as in `4b3e10f6`. The three shared Chinese edits from the source branch are outside this PC change.

## What the checks prove

- Each of the 191 PC keys has seven localizations. The four quantity keys carry `one` and `other`; Chinese uses the same text in both because [CLDR](https://www.unicode.org/cldr/charts/47/supplemental/language_plural_rules.html#zh) only selects `other` for Chinese cardinal counts. Every imported `%@` and `%lld` is preserved. The changed-settings prompt already uses a separate sentence at one.
- Xcode's `xcstringstool` compiles the source catalogue; all 835 draft values, including both forms of the four quantity keys in all five languages, are present as written in the compiled resources. This checks the catalogue, without compiling or opening the app.
- The production `strings.js` is unchanged: 476 keys each for English and French. A memory-only projection checks the same 476 keys in each of the five other languages. The web formatter handles numbers and text in the current projection; the production dictionaries still fall back to English for languages they do not carry.
- `scripts/check strings`, the focused catalogue tests, `scripts/generate_pc.py --check` and the PC `nav.test.mjs` use the English/French dictionaries and the shared source without enabling the drafts.

## Before activation

- See the [validation list](../../working-on-it/validation.md) for fluent review and installed Windows/Linux checks, especially instructions for recovery and file deletion, terminology, text length and focus.
- The companion can resolve Automatic to any of the seven shared languages, but the web page falls back to English when that choice has no dictionary. Before companion startup, the error page splits language tags at the first hyphen: merely exporting `pt-BR` and `zh-Hans` would still leave these error messages in English on a matching system. Verify that explicit choices and both automatic paths use the same supported locale policy, including French as a later preference.
- The web formatter substitutes arguments in encounter order even for positional specifiers. The checked projection has no positional formats; before future copy reorders arguments, check its rendering with distinct synthetic values. Treat catalogue compilation and browser checks as separate proofs.
