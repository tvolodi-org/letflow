/** T-4994: the hand-over of a run (the `outputs` of a scenario).
 *
 *  The setup file of a block registers the company and the personas and hands their names and their
 *  passwords over to the files of the block: the driver writes them at the end of the run to the file
 *  the environment names (UAT_BROWSER_OUTPUTS_FILE), one NAME=value line per name, mode 600, and
 *  NOTHING of them reaches the console. Without the variable there is no file at all, and a scenario
 *  that declares no `outputs` writes none either (the member files of a block never overwrite the
 *  hand-over of the setup file).
 *
 *  The file is written after a red step too: the names that were saved before it are what the next
 *  file needs.
 */
import { existsSync, mkdtempSync, readFileSync, statSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { describe, expect, it, vi } from 'vitest'
import { ActorRegistry } from '../e2e/uat-browser/actors'
import { playScenario, writeOutputs, type Session } from '../e2e/uat-browser/driver'
import { validateScenario, type Scenario } from '../e2e/uat-browser/format'

/** A scratch directory of this run: no path of the machine is written in the test. */
function scratch(): string {
  return mkdtempSync(join(tmpdir(), 'uat-browser-outputs-'))
}

const fakePage = { locator: () => ({}), screenshot: async () => undefined, waitForTimeout: async () => undefined } as never

/** The actors of the run: one platform session and one person of the company. */
function registry(vars: Record<string, string>): ActorRegistry<Session> {
  return new ActorRegistry<Session>(
    {},
    async (name) => ({
      session: { page: fakePage, context: {} as never, bearer: async () => `Bearer ${name}` },
      secrets: [],
    }),
    vars,
  )
}

/** A request that answers 200 with the given body, or the given status. */
function fakeRequest(status: number, body: unknown): never {
  return {
    fetch: async () => ({ status: () => status, text: async () => JSON.stringify(body) }),
  } as never
}

const scenario: Scenario = {
  id: 'T-4994-outputs',
  mode: 'browser',
  language: 'en',
  viewport: '1440x900',
  inputs: [],
  outputs: ['tenant_slug', 'hostname_suffix', 'hr_officer_username', 'hr_officer_password'],
  steps: [{ id: 'S1', actor: 'admin', do: { api: 'GET', path: '/api/v1/me' }, expect: { status: 200 } }],
  cleanup: [],
}

describe('the hand-over of a run (the outputs of a scenario)', () => {
  it('writes the values of the run as NAME=value lines, in the file the environment names', () => {
    const dir = scratch()
    const file = join(dir, 'outputs.txt')
    const vars = {
      tenant_slug: 'uat-tmp-abc',
      hostname_suffix: 'letflow.qa.bizdala.com',
      hr_officer_username: 'uat-hr-officer-abc@example.test',
      hr_officer_password: 'Uat-abc-Hr1!',
    }
    const lines = writeOutputs(scenario, vars, file)
    expect(lines).toEqual([
      'tenant_slug=uat-tmp-abc',
      'hostname_suffix=letflow.qa.bizdala.com',
      'hr_officer_username=uat-hr-officer-abc@example.test',
      'hr_officer_password=Uat-abc-Hr1!',
    ])
    expect(readFileSync(file, 'utf8')).toBe(`${lines.join('\n')}\n`)
  })

  it('the file of the hand-over is readable by its owner only (mode 600)', () => {
    const dir = scratch()
    const file = join(dir, 'outputs.txt')
    writeOutputs(scenario, { tenant_slug: 'uat-tmp-abc' }, file)
    // eslint-disable-next-line no-bitwise
    expect(statSync(file).mode & 0o777).toBe(0o600)
  })

  it('writes nothing when the environment names no file', () => {
    const dir = scratch()
    const file = join(dir, 'outputs.txt')
    expect(writeOutputs(scenario, { tenant_slug: 'uat-tmp-abc' }, undefined)).toEqual([])
    expect(existsSync(file)).toBe(false)
  })

  it('writes no file when the scenario declares no outputs (a member file never overwrites the hand-over)', () => {
    const dir = scratch()
    const file = join(dir, 'outputs.txt')
    const without = { ...scenario, outputs: undefined }
    expect(writeOutputs(without, { tenant_slug: 'uat-tmp-abc' }, file)).toEqual([])
    expect(existsSync(file)).toBe(false)
  })

  it('skips a name the run has no value for', () => {
    const dir = scratch()
    const file = join(dir, 'outputs.txt')
    const lines = writeOutputs(scenario, { tenant_slug: 'uat-tmp-abc' }, file)
    expect(lines).toEqual(['tenant_slug=uat-tmp-abc'])
  })

  it('the values never reach the console', async () => {
    const dir = scratch()
    const file = join(dir, 'outputs.txt')
    const lines: string[] = []
    const spy = vi.spyOn(console, 'log').mockImplementation((...args: unknown[]) => {
      lines.push(args.map(String).join(' '))
    })
    const errSpy = vi.spyOn(console, 'error').mockImplementation((...args: unknown[]) => {
      lines.push(args.map(String).join(' '))
    })
    try {
      const vars = { tenant_slug: 'uat-tmp-abc', hr_officer_password: 'Uat-abc-Hr1!' }
      await playScenario(scenario, registry(vars), vars, {
        outDir: dir,
        base: 'https://qa.example',
        request: fakeRequest(200, {}),
        outputsFile: file,
      })
    } finally {
      spy.mockRestore()
      errSpy.mockRestore()
    }
    expect(readFileSync(file, 'utf8')).toContain('hr_officer_password=Uat-abc-Hr1!')
    expect(lines.join('\n')).not.toContain('Uat-abc-Hr1!')
    expect(lines.join('\n')).not.toContain('uat-tmp-abc')
  })

  it('writes the hand-over after a red step too, for the names saved before it', async () => {
    const dir = scratch()
    const file = join(dir, 'outputs.txt')
    const vars = { tenant_slug: 'uat-tmp-abc' }
    const red = { ...scenario, steps: [{ ...scenario.steps[0], expect: { status: 418 } }] }
    await expect(
      playScenario(red, registry(vars), vars, {
        outDir: dir,
        base: 'https://qa.example',
        request: fakeRequest(200, {}),
        outputsFile: file,
      }),
    ).rejects.toThrow(/^step S1 /)
    expect(readFileSync(file, 'utf8')).toBe('tenant_slug=uat-tmp-abc\n')
  })
})

describe('the validator of the outputs', () => {
  it('accepts a list of names', () => {
    expect(validateScenario({ ...scenario, steps: [{ id: 'S1', actor: 'admin', do: { api: 'GET', path: '/api/v1/me' }, expect: { status: 200 } }], cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'GET', path: '/api/v1/me' }, expect: { status: 200 } }] })).toEqual([])
  })

  it('refuses an empty list and a name that is not a name', () => {
    const base = { ...scenario, steps: [{ id: 'S1', actor: 'admin', do: { api: 'GET', path: '/api/v1/me' }, expect: { status: 200 } }], cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'GET', path: '/api/v1/me' }, expect: { status: 200 } }] }
    expect(validateScenario({ ...base, outputs: [] }).join()).toMatch(/outputs must be a non-empty list/)
    expect(validateScenario({ ...base, outputs: ['a name'] }).join()).toMatch(/must be a name of a value of the run/)
  })
})
