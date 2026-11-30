// @vitest-environment jsdom
/** T-3448: the details panel shows a step's description, and the START node's declared start inputs. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, within } from '@testing-library/react'
import type { LaidOutNode } from '@/utils/canvas/readLayout'
import { NodeDetails } from '../NodeDetails'
import { ProcessDiagramIntlProvider } from '../ProcessDiagramIntlProvider'
import { summariseNode } from '../nodeSummary'
expect.extend(jestDomMatchers)
afterEach(cleanup)

const node = (nodeType: string, attributes: Record<string, unknown>): LaidOutNode => ({
  id: 'n1',
  nodeType,
  label: null,
  attributes,
  x: 0,
  y: 0,
  width: 48,
  height: 48,
})

const show = (n: LaidOutNode) =>
  render(
    <ProcessDiagramIntlProvider>
      <NodeDetails node={n} nodes={[n]} edges={[]} onClose={() => {}} />
    </ProcessDiagramIntlProvider>,
  )

const START = node('START', {
  description: 'The process starts here.',
  start_inputs: [
    { name: 'slug', type: 'string', required: true, source: 'API door or the start form' },
    { name: 'notify_admin', type: 'boolean', required: false, source: 'derived by the server' },
    { type: 'string' },
  ],
})

describe('NodeDetails: description and start inputs', () => {
  it('shows the description and every named start input with type, requiredness and source', () => {
    show(START)
    expect(screen.getByTestId('details-description')).toHaveTextContent('The process starts here.')
    const list = screen.getByTestId('details-start-inputs')
    expect(within(list).getAllByRole('listitem')).toHaveLength(2)
    expect(screen.getByTestId('start-input-slug')).toHaveTextContent('slug · string · requiredAPI door or the start form')
    expect(screen.getByTestId('start-input-notify_admin')).toHaveTextContent('notify_admin · boolean · optionalderived by the server')
    // both keys are known now: no "n other attributes" row
    expect(summariseNode('START', START.attributes).otherCount).toBe(0)
  })

  it('shows a gateway description, and neither block for a step without them', () => {
    show(node('EXCLUSIVE_GATEWAY', { description: 'Tests variables.slug != null.' }))
    expect(screen.getByTestId('details-description')).toHaveTextContent('Tests variables.slug != null.')
    expect(screen.queryByTestId('details-start-inputs')).toBeNull()
    cleanup()
    show(node('END', {}))
    expect(screen.queryByTestId('details-description')).toBeNull()
    expect(screen.queryByTestId('details-start-inputs')).toBeNull()
  })

  it('start_inputs is a START key only: on another step it is counted, not shown', () => {
    const s = summariseNode('SERVICE_TASK', { start_inputs: [{ name: 'x' }] })
    expect(s.startInputs).toBeUndefined()
    expect(s.otherCount).toBe(1)
  })
})
