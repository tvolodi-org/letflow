# Orphans of the stock area (D-169)

Items of `python3 scripts/uat/bp_inventory.py stock` that no business process uses. Not deleted and not judged here: the owner sees this list.

No orphans other than the row below. (`FreezeGuard.hook` was listed earlier; it is called by count_sheet.ex:127 and freeze_guard.ex:71 and is now a function of the BP-STOCK-09 "open" task.)

| function | file:line | what it does | history | why it exists | proposed action |
|---|---|---|---|---|---|
| Letflow.Modules.Stock.VoicePostGuard.check | lib/letflow/modules/stock/voice_post_guard.ex:40 | Server-side checks before a voice command completes the own pending post task (approval right, own instance, no second person needed) | feat(platform voice) POST BY VOICE part B (#5506), T-3581, owner D-232/D-234 | Voice must pass the same checks as the buttons | give a process |
