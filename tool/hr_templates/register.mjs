import { register } from 'node:module';
import { pathToFileURL } from 'node:url';
// Resolves the HR web app's `@/` alias and extensionless imports.
register('./hooks.mjs', import.meta.url);
