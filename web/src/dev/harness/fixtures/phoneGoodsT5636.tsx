/** Harness fixtures of the lists of goods on a phone (T-5636): the movements with the sheet of the filters
 *  open. A shot cannot click, so the render presses the "Filters" button itself; the screen under it is the
 *  journal of `stockJournal.tsx`. */
import { ClickTestId } from './phoneLayoutT5428'
import { stockJournalScreens } from './stockJournal'
import type { HarnessScreen } from '../types'

const journal = stockJournalScreens.find((s) => s.name === 'stock-journal-split')

export const phoneGoodsT5636Screens: HarnessScreen[] = journal
  ? [
      {
        ...journal,
        name: 'stock-movements-filters-open',
        render: (ctx) => <ClickTestId testId="filter-bar-filters">{journal.render(ctx)}</ClickTestId>,
      },
    ]
  : []
