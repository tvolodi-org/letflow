/** T-5426: `screenshot.sh --all-list` takes the wide shot of a list screen in place of the ru dark 1440 one.
 *  Firefox and the dev server are fakes on PATH: only the script's own choice of shots is under test. */
import { describe, expect, it } from 'vitest'
import { execFileSync } from 'node:child_process'
import { chmodSync, mkdtempSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'

const SCRIPT = resolve(process.cwd(), 'scripts/screenshot.sh')

function shoot(mode: '--all' | '--all-list'): string[] {
  const dir = mkdtempSync(join(tmpdir(), 'shot-script-'))
  try {
    const fake = (name: string, body: string) => {
      writeFileSync(join(dir, name), `#!/usr/bin/env bash\n${body}\n`)
      chmodSync(join(dir, name), 0o755)
    }
    // `npx vite --host H --port N ...`: any HTTP server on that port will do.
    fake('npx', 'exec python3 -I -m http.server "$5" --bind 127.0.0.1')
    fake('firefox', 'while [ $# -gt 0 ]; do [ "$1" = --screenshot ] && { echo png > "$2"; exit 0; }; shift; done; exit 1')
    execFileSync('bash', [SCRIPT, mode, 'some-screen'], {
      env: { ...process.env, PATH: `${dir}:${process.env.PATH}`, FIREFOX: join(dir, 'firefox'), TEAM_TASKDIR: dir },
      stdio: 'pipe',
    })
    return readdirSync(join(dir, 'shots')).sort()
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
}

describe('screenshot.sh', () => {
  it('--all-list replaces the ru dark 1440 shot by a light 2133 one', () => {
    const all = shoot('--all')
    const list = shoot('--all-list')
    expect(all).toHaveLength(12)
    expect(list).toHaveLength(12)
    expect(list).toContain('some-screen-light-2133.png')
    expect(list).not.toContain('some-screen-ru-dark-1440.png')
    expect(all).toContain('some-screen-ru-dark-1440.png')
    expect(all).not.toContain('some-screen-light-2133.png')
  }, 60_000)
})
