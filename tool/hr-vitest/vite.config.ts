import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { defineConfig } from 'vitest/config'

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..')
const functionsRoot = path.join(root, 'backends/hr/supabase/functions')
process.chdir(path.join(root, 'backends/hr'))

export default defineConfig({
  cacheDir: path.join(root, 'tool/hr-vitest/node_modules/.vitest-cache'),
  resolve: {
    alias: [
      {
        find: /^npm:@supabase\/supabase-js@2$/,
        replacement: '@supabase/supabase-js',
      },
      {
        find: '@',
        replacement: path.join(root, 'tool/hr-vitest/contracts/src'),
      },
    ],
  },
  test: {
    include: [
      path.join(functionsRoot, '**/*.test.ts'),
      path.join(root, 'backends/invest/api/cron/**/*.test.ts'),
    ],
    environment: 'node',
    fsModuleCache: false,
    testTimeout: 20_000,
  },
})
