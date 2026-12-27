// @vitest-environment jsdom
/** N9 — the shared Field: `permanent` announces under the control that the value cannot change after saving. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { Field } from '../Field'
import { formMessages } from '../formMessages'

expect.extend(jestDomMatchers)
afterEach(cleanup)

describe('Field permanent', () => {
  it('permanent shows the text under the control', () => {
    render(<Field label="Code" permanent locale="en"><input /></Field>)
    expect(screen.getByText('Cannot be changed after saving')).toHaveClass('lf-hint')
  })
  it('permanent with a hint shows both', () => {
    render(<Field label="Code" permanent hint="Letters only" locale="en"><input /></Field>)
    expect(screen.getByText(/Cannot be changed after saving Letters only/)).toBeInTheDocument()
  })
  it('the permanent note and the hint stand on two lines', () => {
    // the gui review of 27 Dec 2026: two texts in one slot read as one run-on sentence
    const { container } = render(<Field label="Code" permanent hint="Letters only" locale="en"><input /></Field>)
    const hint = container.querySelector('.lf-hint') as HTMLElement
    expect(hint.querySelector('br')).toBeTruthy()
    expect(hint.textContent).toContain('Cannot be changed after saving')
    expect(hint.textContent).toContain('Letters only')
  })
  it('a hint without the permanent note stands on its own', () => {
    render(<Field label="Code" hint="Letters only" locale="en"><input /></Field>)
    expect(screen.getByText('Letters only')).toHaveClass('lf-hint')
  })
  it('error replaces it', () => {
    render(<Field label="Code" permanent error="Bad" locale="en"><input /></Field>)
    expect(screen.queryByText('Cannot be changed after saving')).toBeNull()
    expect(screen.getByText('Bad')).toBeInTheDocument()
  })
  it('aria-describedby includes it', () => {
    render(<Field label="Code" permanent locale="en"><input /></Field>)
    expect(screen.getByLabelText('Code')).toHaveAccessibleDescription('Cannot be changed after saving')
  })
  it('ru and kk', () => {
    expect(formMessages.ru.permanent).toBe('Нельзя изменить после сохранения')
    expect(formMessages.kk.permanent).not.toBe(formMessages.ru.permanent)
    render(<Field label="Код" permanent locale="ru"><input /></Field>)
    expect(screen.getByText('Нельзя изменить после сохранения')).toBeInTheDocument()
  })
  it('no permanent, no text', () => {
    render(<Field label="Code" readOnly locale="en"><input /></Field>)
    expect(screen.queryByText('Cannot be changed after saving')).toBeNull()
  })
})

describe('Field required (REQ-961)', () => {
  it('draws the mark after the label and gives the control aria-required', () => {
    const { container } = render(<Field label="Code" required locale="en"><input /></Field>)
    const label = container.querySelector('label') as HTMLElement
    const star = container.querySelector('.lf-label__req') as HTMLElement
    expect(star).toHaveTextContent('*')
    expect(label.textContent).toContain('Code')
    expect(label.textContent?.indexOf('*')).toBeGreaterThan(label.textContent?.indexOf('Code') ?? -1)
    expect(screen.getByLabelText(/^Code/)).toHaveAttribute('aria-required', 'true')
  })

  it('the star is aria-hidden and the word of the required state stands in the accessibility tree', () => {
    const { container } = render(<Field label="Code" required locale="en"><input /></Field>)
    expect(container.querySelector('.lf-label__req')).toHaveAttribute('aria-hidden', 'true')
    expect(screen.getByText('required')).toHaveClass('sr-only')
  })

  it('a field without the prop has neither the mark nor aria-required', () => {
    const { container } = render(<Field label="Code" locale="en"><input /></Field>)
    expect(container.querySelector('.lf-label__req')).toBeNull()
    expect(screen.getByLabelText('Code')).not.toHaveAttribute('aria-required')
  })

  it('ru and kk', () => {
    expect(formMessages.ru.required).toBe('обязательно')
    expect(formMessages.kk.required).not.toBe(formMessages.ru.required)
    render(<Field label="Код" required locale="ru"><input /></Field>)
    expect(screen.getByText('обязательно')).toBeInTheDocument()
  })
})
