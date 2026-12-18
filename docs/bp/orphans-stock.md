# Orphans of the stock area (D-169)

Items of `python3 scripts/uat/bp_inventory.py stock` that no business process uses. Not deleted and not judged here: the owner sees this list.

The area has no orphan row. (`FreezeGuard.hook` was listed earlier; it is called by count_sheet.ex and lib/letflow/modules/stock/freeze_guard.ex::Letflow.Modules.Stock.FreezeGuard.check and is now a function of the BP-STOCK-09 "open" task. `VoicePostGuard.check` is a function of the BP-STOCK-17 post-direct task.)
