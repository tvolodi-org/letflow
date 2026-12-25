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
