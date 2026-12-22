import { defineConfig, mergeConfig } from 'vitest/config'
import viteConfig from './vite.config'

// The machine-wide test runner caps workers with VITEST_MAX_FORKS / VITEST_MAX_THREADS; vite.config.ts maps them to
// vitest 5's maxWorkers (poolOptions and minForks/minThreads no longer exist, so there is no pool floor to set).
export default mergeConfig(
  viteConfig,
  defineConfig({
    test: {
      setupFiles: ['./tests/support/vitest.setup.ts'],
      // T-5013: the vitest default of 5000 ms is too tight for the heavy files of this tree on a
      // loaded host: a test that passes alone in 4900 ms fails at 5200 ms in the full run, and the
      // red lands in no file of the diff of the task that ran it (T-4948 named the AppShell toast
      // test, T-5005 gave that one test a budget of its own). 15000 ms is the budget the slow
      // files of the tree already ask for. The budget of the hooks follows the budget of the test.
      testTimeout: 15000,
      hookTimeout: 15000,
    },
  }),
)
