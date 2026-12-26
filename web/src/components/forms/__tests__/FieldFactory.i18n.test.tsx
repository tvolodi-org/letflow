// @vitest-environment jsdom
/** T-5196 (GUI audit F31): the select placeholder option of the field factory speaks the UI language. */
import { cleanup } from '@testing-library/react'
import { afterEach, describe, expect, it } from 'vitest'
import { getUiLocale, useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { fieldFactoryMessages } from '../fieldFactoryMessages'

afterEach(cleanup)
describe('FieldFactory messages', () => {
  it.each(['ru', 'kk'] as const)('%s: not the English literal', (l: UiLocale) => {
    useUiLocaleStore.getState().setLocaleTransient(l)
    expect(getUiLocale()).toBe(l)
    expect(fieldFactoryMessages[getUiLocale()].selectOption).not.toBe('Select option')
  })
  it('en: unchanged', () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    expect(fieldFactoryMessages[getUiLocale()].selectOption).toBe('Select option')
  })
})
