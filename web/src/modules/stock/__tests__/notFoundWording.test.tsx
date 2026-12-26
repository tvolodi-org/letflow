// @vitest-environment jsdom
/** GH audit N19 / platform NOTES rule 26: a missing record is "not found" with a way back, never "not available to you". */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
import { MemoryRouter } from 'react-router-dom'
import { RegisterError } from '../register/RegisterShell'
import { stockMessages } from '../stockMessages'
import { docEn, docRu, docKk } from '../documents/documentsMessages'
import { countsEn, countsRu, countsKk } from '../counts/countsMessages'
import { lowEn, lowRu, lowKk } from '../lowStock/lowStockMessages'

expect.extend(jestDomMatchers)
afterEach(() => cleanup())

const show = (err: unknown, back?: { to: string; label: string }) =>
  render(
    <MemoryRouter>
      <IntlProvider locale="en" messages={stockMessages.en}>
        <RegisterError error={err} onRetry={() => {}} back={back} />
      </IntlProvider>
    </MemoryRouter>,
  )

describe('RegisterError not found', () => {
  it('404 shows the not-found text, not the old one', () => {
    show({ status: 404 })
    expect(screen.getByText(/^Not found\./)).toBeInTheDocument()
    expect(screen.queryByText(/not available to you/)).toBeNull()
    expect(screen.queryByTestId('register-not-found-back')).toBeNull()
  })
  it('404 with back shows the link', () => {
    show({ status: 404 }, { to: '/admin/stock/conclusions', label: 'Back to the list' })
    expect(screen.getByTestId('register-not-found-back')).toHaveAttribute('href', '/admin/stock/conclusions')
  })
  it('403 still shows the forbidden text and no link', () => {
    show({ status: 403 }, { to: '/x', label: 'Back' })
    expect(screen.getByText(stockMessages.en['stock.error.forbidden'])).toBeInTheDocument()
    expect(screen.queryByTestId('register-not-found-back')).toBeNull()
  })
})

describe('the four not-found ids never say no access', () => {
  const ids = ['stock.error.notFound', 'stock.doc.error.notFound', 'counts.error.notFound', 'stock.low.err.notFound']
  const all: Record<string, Record<string, string>[]> = {
    en: [stockMessages.en, docEn, countsEn, lowEn],
    ru: [stockMessages.ru, docRu, countsRu, lowRu],
    kk: [stockMessages.kk, docKk, countsKk, lowKk],
  }
  for (const lang of ['en', 'ru', 'kk']) {
    it(`${lang}`, () => {
      for (const id of ids) {
        const v = all[lang].map((m) => m[id]).find(Boolean)
        expect(v, id).toBeTruthy()
        expect(v).not.toMatch(/not available to you|недоступ|қолжетімді емес/)
      }
    })
  }
})
