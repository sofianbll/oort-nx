/* The core's own rule (AppLocale.supported), for the page that says Oort could not start: the core is not there to ask.
   tests/languages.json holds both to the same answers. */
const known = tag => {
  const [base, ...rest] = tag.replaceAll('_', '-').toLowerCase().split('-').filter(Boolean);
  if (base === 'pt') return 'pt-BR';
  // Traditional Chinese is another script: the player's next language is a better guess.
  if (base === 'zh') return rest.includes('hans') || !rest.some(x => ['hant', 'tw', 'hk', 'mo'].includes(x)) ? 'zh-Hans' : null;
  return base;
};
export const languageFor = (preferred, offered) => preferred.map(known).find(x => offered.includes(x)) ?? 'en';
