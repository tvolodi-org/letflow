// @vitest-environment jsdom
import { describe, expect, it } from 'vitest'
import { getInstalledModuleDefinitions } from '../registry'
import type { ModuleDefinition } from '../types'
import type { RouteObject } from 'react-router-dom'

const fixtureRouteObjects: RouteObject[] = [{ path: '/sample' }]

const fixtureDefinitions: ModuleDefinition[] = [
  {
    id: 'sample',
    depends_on: [],
    routeObjects: fixtureRouteObjects,
  },
]

describe('module registry (REQ-406, ISS-0844)', () => {
  it('returns only the installed modules\' definitions', () => {
    const installed = [
      { module_id: 'sample', version: '1.0.0' },
      { module_id: 'other', version: '2.0.0' },
    ]

    expect(getInstalledModuleDefinitions(installed, fixtureDefinitions)).toEqual(fixtureDefinitions)
  })

  it('returns an empty array when no module is installed', () => {
    const installed = [{ module_id: 'missing', version: '1.0.0' }]

    expect(getInstalledModuleDefinitions(installed, fixtureDefinitions)).toEqual([])
  })

  it('REGISTERED_MODULE_ROUTE_OBJECTS derives one guard-wrapped entry per registered module', async () => {
    // Route objects are derived from REGISTERED_MODULES (single source of truth), not a parallel list.
    const { REGISTERED_MODULES, REGISTERED_MODULE_ROUTE_OBJECTS } = await import('../registry')
    expect(REGISTERED_MODULE_ROUTE_OBJECTS).toHaveLength(REGISTERED_MODULES.length)
  })
})
