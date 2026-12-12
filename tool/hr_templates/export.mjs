// Exports Dutiva HR's document templates from the HR web app's TypeScript
// data (`src/features/documents/data`, or the legacy `app` layout) to the JSON the core reads
// (`core/dutiva-core/src/data/hr_templates.json`, ADR-0020 decision 8).
// Node's own type stripping reads the TypeScript; `hooks.mjs` resolves the
// web app's `@/` alias and extensionless imports. No dependency to install.
//
//   HR_SRC=<hr repo>/src node --experimental-strip-types --import ./tool/hr_templates/register.mjs \
//     tool/hr_templates/export.mjs core/dutiva-core/src/data/hr_templates.json
//
// At cutover (ADR-0020 decision 10) the JSON becomes the templates' home and
// this export is retired with the React app.
import { existsSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const SRC = process.env.HR_SRC;
if (!SRC) throw new Error('set HR_SRC to the HR repo src folder');
const dataDir = [
  `${SRC}/features/documents/data`,
  `${SRC}/features/app/documents/data`,
].find((path) => existsSync(path));
if (!dataDir) throw new Error('documents data folder not found in the HR source');
const at = (p) => pathToFileURL(`${dataDir}/${p}`).href;
const templates = await import(at('templates/index.ts'));
const customPath = [
  `${SRC}/features/documents/customTemplates.ts`,
  `${SRC}/features/app/documents/customTemplates.ts`,
].find((path) => existsSync(path));
if (!customPath) throw new Error('customTemplates.ts not found in the HR source');
const custom = await import(pathToFileURL(customPath).href);
const data = await import(at('index.ts'));
const keep = ({ usageCount: _u, updatedAt: _d, ...t }) => t;
/* The shipped catalogue is docTemplates plus the four ported legacy
   templates (T17–T20). Reading docTemplates alone silently exported a
   46-template partial library. */
const allTemplates = [...templates.docTemplates, ...custom.customTemplates].sort((a, b) =>
  a.tid.localeCompare(b.tid),
);
const out = {
  templates: allTemplates.map(keep),
  categories: data.templateCategories,
  jurisdictions: data.jurisdictionInfo,
  sizeThresholds: data.sizeThresholds,
  unionNote: data.unionNote,
  disclaimer: data.DOC_DISCLAIMER_NOTE,
};
writeFileSync(process.argv[2], JSON.stringify(out) + '\n');
console.log(`hr_templates: ${out.templates.length} templates, ${out.categories.length} categories`);
