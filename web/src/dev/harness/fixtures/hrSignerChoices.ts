/** The Signers list a document of the harness screens may name (T-5366). Invented people only (D-261). */
import type { FixtureRoute } from '../types'

const DIRECTOR = {
  record_id: 's-1',
  legal_entity_id: 'le-1',
  name: 'Invented Director',
  title: 'Директор',
  title_kk: 'Директор',
  basis: 'charter',
  valid_from: '2026-01-01',
  valid_to: null,
  main: true,
  expired: false,
}
const DEPUTY = {
  record_id: 's-2',
  legal_entity_id: 'le-1',
  name: 'Invented Deputy Director',
  title: 'Заместитель директора по административным вопросам',
  title_kk: 'Директордың әкімшілік мәселелер жөніндегі орынбасары',
  basis: 'power_of_attorney',
  basis_number: '7',
  basis_date: '2026-01-01',
  valid_from: '2026-01-01',
  // ended before the date of the harness contract (10 January 2026)
  valid_to: '2026-01-05',
  main: false,
  expired: true,
}

/** A signer whose period begins after the date of the harness documents. */
const LATER = {
  record_id: 's-3',
  legal_entity_id: 'le-1',
  name: 'Invented Later Director',
  title: 'Директор',
  title_kk: 'Директор',
  basis: 'charter',
  valid_from: '2030-01-01',
  valid_to: null,
  main: false,
  expired: false,
}

/** `selected` is the period the answer marks as the default; `none` is a company without a signer. */
export function signerChoicesRoute(selected: 'director' | 'deputy' | 'none' = 'director'): FixtureRoute {
  const items = selected === 'none' ? [] : [DIRECTOR, DEPUTY]
  const defaultId = selected === 'none' ? null : selected === 'deputy' ? DEPUTY.record_id : DIRECTOR.record_id
  return {
    match: (path, method) => path.split('?')[0] === '/api/v1/modules/hr/signers' && method === 'GET',
    reply: () => ({
      status: 200,
      body: {
        company_id: 'le-1',
        default_id: defaultId,
        main_id: selected === 'none' ? null : DIRECTOR.record_id,
        items,
        others: selected === 'none' ? [] : [LATER],
      },
    }),
  }
}
