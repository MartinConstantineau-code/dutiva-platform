// Exports Dutiva HR's guided workflows, reference guides and knowledge
// articles from the HR web app's TypeScript to the JSON the core reads
// (ADR-0020): `core/dutiva-core/src/data/hr_flows.json` and
// `hr_guides.json`. Run as `export.mjs` is:
//
//   HR_SRC=<hr repo>/src node --import ./tool/hr_templates/register.mjs \
//     tool/hr_templates/export_content.mjs core/dutiva-core/src/data
//
// A flow step's `resolve` and `evaluate` are code, not data: each is named
// here and the core implements the name (`hr_flows.rs`). An unknown one
// stops the export, so no step reaches the core without its rule.
import { writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const SRC = process.env.HR_SRC;
if (!SRC) throw new Error('set HR_SRC to the HR repo src folder');
const at = (p) => pathToFileURL(`${SRC}/features/app/${p}`).href;

/** `<flow slug>/<step id>` → the core's name for its rule. */
const RESOLVERS = {
  'severance-amount-ontario/years': 'goto:months',
  'severance-amount-ontario/months': 'months_0_11:wages:bad_months',
  'severance-amount-ontario/wages': 'goto:amount',
  'statutory-notice-ontario/months': 'on_notice_floor',
};
const FORMULAS = { 'severance-amount-ontario/amount': 'on_esa_severance' };

const { flows } = await import(at('flows/data/index.ts'));
const out = flows.map((flow) => ({
  ...flow,
  steps: flow.steps.map((step) => {
    const key = `${flow.slug}/${step.id}`;
    const { resolve, evaluate, ...rest } = step;
    if (resolve) {
      if (!RESOLVERS[key]) throw new Error(`no core rule named for ${key}.resolve`);
      rest.resolver = RESOLVERS[key];
    }
    if (evaluate) {
      if (!FORMULAS[key]) throw new Error(`no core rule named for ${key}.evaluate`);
      rest.formula = FORMULAS[key];
    }
    for (const [k, v] of Object.entries(rest)) {
      if (typeof v === 'function') throw new Error(`${key}.${k} is code the core does not know`);
    }
    return rest;
  }),
}));
writeFileSync(`${process.argv[2]}/hr_flows.json`, JSON.stringify({ flows: out }) + '\n');

const { referenceGuides } = await import(at('reference/data/index.ts'));
const { knowledgeItems } = await import(at('views/knowledge/knowledgeItems.ts'));
writeFileSync(
  `${process.argv[2]}/hr_guides.json`,
  JSON.stringify({ guides: referenceGuides, articles: knowledgeItems }) + '\n',
);
console.log(`hr_content: ${out.length} flows, ${referenceGuides.length} guides, ${knowledgeItems.length} articles`);
