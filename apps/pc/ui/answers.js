/* Where a question's answers stand: the Mac's order (ActionBarOrder.swift). They are given from the advised one to the way
   back; `danger` marks what loses something. Up to three, a row of two groups: the way back on the left and the main answer
   last on the right, or, of three, what loses something apart on the far left. From four, a column: the main answer first,
   the way back last. */
export const arrange = answers => {
  const back = answers.length > 1 ? answers.slice(-1) : [], rest = answers.slice(0, answers.length - back.length);
  const safe = rest.filter(a => !a.danger), danger = rest.filter(a => a.danger), main = safe.slice(0, 1), others = safe.slice(1);
  if (answers.length > 3) return { column: true, groups: [[...main, ...others, ...danger, ...back]] };
  const groups = danger.length && answers.length === 3 ? [danger, [...back, ...others, ...main]] : [back, [...danger, ...others, ...main]];
  return { column: false, groups: groups.filter(group => group.length) };
};
