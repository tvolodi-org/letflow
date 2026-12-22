import { defineConfig, mergeConfig } from 'vitest/config'
import viteConfig from './vite.config'

// The machine-wide test runner caps workers with VITEST_MAX_FORKS / VITEST_MAX_THREADS; vite.config.ts maps them to
// vitest 5's maxWorkers (poolOptions and minForks/minThreads no longer exist, so there is no pool floor to set).
// T-5005: the vitest default budget of a test is 5000 ms, and it is the budget of EVERY test of the suite. A
// loaded host (the full run of the web check carries 7174 tests on a host that runs other work) pushes a cold
// render and its dynamic imports past 5000 ms, and the case then fails on the clock instead of on its
// assertion. The budget is a property of the host, not of the case, so it is raised once here for the whole
// suite; a case that needs less than the default keeps the default.
export default mergeConfig(
  viteConfig,
  defineConfig({ test: { setupFiles: ['./tests/support/vitest.setup.ts'], testTimeout: 15000 } }),
)
