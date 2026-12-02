# Picker sheet, 390 px (flutter widget render, test font; HEAD = branch team/T-3550 + uncommitted edits)
| state | shot | match |
|---|---|---|
| before typing | picker-1-before-typing.png | yes |
| code beyond first 200 found by server | picker-2-code-beyond-200.png | yes |
| search in progress (spinner, no "nothing found") | picker-3-in-progress.png | yes |
| no match (after server answered) | picker-4-no-match.png | yes |
| server error with retry | picker-5-error-retry.png | yes |
Name-match uses the same list as the code match (server queries code then name). Light theme/ru/kk/dark: no new strings or colours; the sheet uses existing tr keys.

Caveat: these are widget-test renders with the test font; text shows as boxes, so Russian wording and label clipping cannot be judged from them. 'match yes' means layout and state only.
