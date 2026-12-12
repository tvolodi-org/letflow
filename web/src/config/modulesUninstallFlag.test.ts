// @vitest-environment node
/**
* REQ-630 F1-F3: the module uninstall flag is OFF by default in every
 * non-dev build. Behavioural default + a static assertion over the committed
 * env files, deploy/CI files and vite config that nothing committed sets it true.
 *
 * The one exception (owner case, 2026-12-11): the QA deploy script builds the
 * web bundle with the flag ON, so the module lifecycle screen is reachable on QA.
 * It is a build argument of one container, not an env file.
 */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { existsSync, readdirSync, readFileSync, statSync } from 'node:fs'
import path from 'node:path'
import { isModulesUninstallEnabled } from './modulesUninstallFlag'

const WEB_ROOT = path.resolve(__dirname, '..', '..')
const REPO_ROOT = path.resolve(WEB_ROOT, '..')

it('F2 the env template documents the flag as false', () => {
  expect(readFileSync(path.join(WEB_ROOT, '.env.example'), 'utf-8')).toMatch(/^VITE_MODULES_UNINSTALL_ENABLED=false$/m)
})

afterEach(() => {
  vi.unstubAllEnvs()
})

describe('isModulesUninstallEnabled', () => {
  it('is off when the variable is unset', () => {
    vi.stubEnv('VITE_MODULES_UNINSTALL_ENABLED', '')
    expect(isModulesUninstallEnabled()).toBe(false)
  })

  it('is on only for the exact value true', () => {
    vi.stubEnv('VITE_MODULES_UNINSTALL_ENABLED', 'true')
    expect(isModulesUninstallEnabled()).toBe(true)
    for (const v of ['TRUE', '1', 'yes', 'false', ' true', 'on']) {
      vi.stubEnv('VITE_MODULES_UNINSTALL_ENABLED', v)
      expect(isModulesUninstallEnabled()).toBe(false)
    }
  })
})

function listFiles(dir: string, out: string[] = []): string[] {
  if (!existsSync(dir)) return out
  for (const name of readdirSync(dir)) {
    const full = path.join(dir, name)
    if (statSync(full).isDirectory()) listFiles(full, out)
    else out.push(full)
  }
  return out
}

/** A line that assigns VITE_MODULES_UNINSTALL_ENABLED a true value (env-file, compose,
 *  Dockerfile ARG/ENV, shell style or a `docker run -e` argument), ignoring comment-only
 *  lines. The `docker run` form is the one the QA deploy script uses, so a detector that
 *  does not cover it would pass over the very file that matters. */
const ENABLES_FLAG = /^\s*(?!#)(?:export\s+|ENV\s+|ARG\s+|-\s+|-\w+\s+)?VITE_MODULES_UNINSTALL_ENABLED\s*[=:]\s*["']?true\b/im

/** The path of a file relative to the repository root, with forward slashes. */
function rel(file: string): string {
  return path.relative(REPO_ROOT, file).split(path.sep).join('/')
}

describe('committed build configuration never enables the flag', () => {
  const webEnvFiles = readdirSync(WEB_ROOT)
    .filter((n) => n.startsWith('.env') && !n.endsWith('.local'))
    .map((n) => path.join(WEB_ROOT, n))
  const deployFiles = [
    ...listFiles(path.join(REPO_ROOT, 'deploy')),
    ...listFiles(path.join(REPO_ROOT, '.github')),
  ].filter((f) => existsSync(f) && !path.basename(f).startsWith('.env'))
  // The committed env templates and the vite config: the flag is off in every one of them.
  const envFiles = [
    ...webEnvFiles,
    path.join(REPO_ROOT, '.env.example'),
    path.join(REPO_ROOT, 'deploy/.env.example'),
    path.join(WEB_ROOT, 'vite.config.ts'),
  ].filter((f) => existsSync(f))

  // The ONE documented exception (owner case, 2026-12-11): the QA deploy script builds
  // the web bundle with the flag ON, so the module lifecycle screen is reachable on QA.
  // It is a build argument of one container -- not an env file, not a compose file, not
  // a workflow, not the CI build and not the production build. The script's own test
  // pins the same exception (test/letflow/qa_modules_uninstall_flag_test.exs).
  const QA_SCRIPT = 'deploy/redeploy-qa.sh'

  it('scans at least the committed web env template and vite config', () => {
    expect(webEnvFiles.some((f) => f.endsWith('.env.example'))).toBe(true)
    expect(existsSync(path.join(WEB_ROOT, 'vite.config.ts'))).toBe(true)
  })

  for (const file of envFiles) {
    it(`${rel(file)} does not set it true`, () => {
      expect(readFileSync(file, 'utf-8')).not.toMatch(ENABLES_FLAG)
    })
  }

  it('the QA deploy script is the only committed build file that enables it', () => {
    const enabling = deployFiles.filter((f) => readFileSync(f, 'utf-8').match(ENABLES_FLAG))
    expect(enabling.map(rel).sort()).toEqual([QA_SCRIPT])
  })

  it('the detector itself flags an enabling line (guards against a vacuous pass)', () => {
    expect('VITE_MODULES_UNINSTALL_ENABLED=true').toMatch(ENABLES_FLAG)
    expect('ENV VITE_MODULES_UNINSTALL_ENABLED=true').toMatch(ENABLES_FLAG)
    expect('# VITE_MODULES_UNINSTALL_ENABLED=true').not.toMatch(ENABLES_FLAG)
    expect('VITE_MODULES_UNINSTALL_ENABLED=false').not.toMatch(ENABLES_FLAG)
    // the form the QA deploy script uses: a `docker run -e` argument
    expect('-e VITE_MODULES_UNINSTALL_ENABLED=true').toMatch(ENABLES_FLAG)
  })
})
