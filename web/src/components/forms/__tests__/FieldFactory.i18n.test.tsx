// @vitest-environment jsdom
/** T-5196 (GUI audit F31): the blank option of the field factory select speaks the UI language. */
import { cleanup, render, screen } from '@testing-library/react'
import { useForm, type FieldValues } from 'react-hook-form'
import { afterEach, describe, expect, it } from 'vitest'
import { GLOSSARY } from '@/i18n/glossary'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import type { TaskFormField } from '@/types/forms'
import { renderFormField } from '../FieldFactory'

const OLD_ENGLISH = ['Select option']
const FIELD: TaskFormField = { name: 'priority', required: false, type: 'select', title: 'Priority', enum: ['low', 'high'] }

function Host() {
  const { register, control } = useForm<FieldValues>()
  return <>{renderFormField('priority', FIELD, undefined, undefined, register('priority'), undefined, control)}</>
}

afterEach(cleanup)
describe('FieldFactory select placeholder', () => {
  it.each(['ru', 'kk'] as const)('%s: the glossary word, no English literal', (l: UiLocale) => {
    useUiLocaleStore.getState().setLocaleTransient(l)
    render(<Host />)
    expect(screen.getByRole('option', { name: GLOSSARY['form.selectOption'][l] })).toBeTruthy()
    for (const t of OLD_ENGLISH) expect(document.body.textContent).not.toContain(t)
  })
  it('en: unchanged text', () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    render(<Host />)
    expect(screen.getByRole('option', { name: 'Select option' })).toBeTruthy()
  })
})
