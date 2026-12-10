/** T-4348: the actor mechanism. An actor name of a scenario -> a logged-in browser context made in THIS run, once, on first
 *  use. `admin` is the platform administrator the leg already logged in (the saved state). Any other actor is a person the
 *  product's own flow made in the same run (the first admin of a registered tenant, a user the tenant admin added): the
 *  scenario saves the address and the initial password from an API answer and declares the actor with `${vars}`.
 *  The registry knows nothing about Playwright: `open` is injected (the driver gives the real one, the offline test a fake). */
import type { ActorSpec } from './format'
import { subst } from './format'

export interface ActorSession<S> {
  session: S
  /** Strings that must never reach a picture, a line or a save (the password of this actor). */
  secrets: string[]
}

export class ActorRegistry<S> {
  private readonly made = new Map<string, Promise<ActorSession<S>>>()

  constructor(
    private readonly specs: Record<string, ActorSpec>,
    private readonly open: (name: string, spec: ActorSpec, resolved: { username?: string; password?: string }) => Promise<ActorSession<S>>,
    private readonly vars: Record<string, string>,
  ) {}

  /** The names this registry can serve: `admin` always, plus the declared ones. */
  names(): string[] {
    return ['admin', ...Object.keys(this.specs).filter((n) => n !== 'admin')]
  }

  /** Logged-in session of an actor; the same promise for every later use (one login per actor per run). */
  get(name: string): Promise<ActorSession<S>> {
    const have = this.made.get(name)
    if (have) return have
    const spec = name === 'admin' ? (this.specs.admin ?? { login: 'platform' as const }) : this.specs[name]
    if (!spec) return Promise.reject(new Error(`actor ${name} is not declared`))
    let resolved: { username?: string; password?: string }
    try {
      resolved = {
        username: spec.username === undefined ? undefined : subst(spec.username, this.vars),
        password: spec.password === undefined ? undefined : subst(spec.password, this.vars),
      }
    } catch (e) {
      return Promise.reject(e as Error)
    }
    let opened: ActorSpec = spec
    try {
      if (spec.base !== undefined) opened = { ...spec, base: subst(spec.base, this.vars) }
    } catch (e) {
      return Promise.reject(e as Error)
    }
    const made = this.open(name, opened, resolved)
    this.made.set(name, made)
    return made
  }

  /** Every secret of every actor made so far. */
  async secrets(): Promise<string[]> {
    const all = await Promise.all([...this.made.values()].map((m) => m.catch(() => null)))
    return all.flatMap((a) => a?.secrets ?? [])
  }

  /** The sessions made so far, for the driver to close at the end. */
  async sessions(): Promise<S[]> {
    const all = await Promise.all([...this.made.values()].map((m) => m.catch(() => null)))
    return all.flatMap((a) => (a ? [a.session] : []))
  }
}
