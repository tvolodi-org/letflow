# Process-owner questions of the HR slice (the four requirement tasks of 23 Dec 2026)

Written 2026-12-23 by the business analyst (task T-5185, the fourth and the last of the chain: T-5182 setup
and access, T-5183 orders, T-5184 hiring and dismissal and leave, T-5185 working calendar). This page only
lists: it decides nothing, adds no question of its own and changes no source text. Each line is one
question, the default the build applies meanwhile, and where the text lives. A default is an interim rule
of the register entry, never a decision of the owner. Everything here stays open until the process owner
answers it.

Sources read: `docs/requirements.yaml` (the entries REQ-948, REQ-950, REQ-951, REQ-953, REQ-954 and
REQ-956, their OPEN POINTS blocks), `docs/bp/hr/h5-vacation.md` (sections 2, 3 and 9), `docs/bp/hr/h7-bonus-director-open-processes.md`
(sections 2 and 7), `docs/bp/hr/h9-working-calendar.md` (sections 3.4, 4, 7 and 12) and `docs/bp/hr/README.md`
(the open point 4).

## T-5182 -- HR setup and access (REQ-948, the row BP-HR-04)

1. May the name or the title of a Company signer period that an order of the company names be corrected at all, and what do those orders show afterwards? DEFAULT: no -- a period that covers the `order_date` of an order in the state approved, printed or closed is refused with 422 `signer_period_in_use` and nothing is written, so the paper and the reprint carry the same words; an order already printed is a snapshot and is never rewritten. -- to be confirmed by the process owner. (REQ-948, open point 1)
2. Is a change of a period refused when the new range would overlap another period of the same company? DEFAULT: yes -- the rule and the code of the add (422 `signer_period_overlap`). -- to be confirmed by the process owner. (REQ-948, open point 2)
3. May the start of a period (`valid_from`) be changed? DEFAULT: no -- a body that carries `valid_from` is refused with 422 `field_not_allowed` naming the key. -- to be confirmed by the process owner. (REQ-948, open point 3)
4. May a backdated add change what the reprint of an order of the company shows? DEFAULT: the add keeps the behaviour of today (a `valid_from` after the start of the open period and on or before the `order_date` closes the open period the day before and gives that date a new signer, so the reprint carries the new signer while the paper already signed keeps its words); the entry changes nothing of the add. -- to be confirmed by the process owner. (REQ-948, open point 4)

## T-5183 -- HR orders (REQ-950 and REQ-951, the row BP-HR-72)

5. Is the amount of a line of the order shown on the screen of the director rounded, or shown as the server sent it? DEFAULT: as the server sent it (the text of the line as it was typed); the printed form rounds it to two decimals, so the screen and the printed form may read the same number in two ways. -- to be confirmed by the process owner. (REQ-950, the OPEN POINT of the amount of a line; that entry numbers its open points by no number, it carries them as unnumbered OPEN POINT blocks)
6. Are the salary in words and the acquaintance word of a hiring order drawn on the screen of the director? DEFAULT: yes -- every key of the kind of the order that the answer carries is drawn, with no exception. -- to be confirmed by the process owner. (REQ-950, the OPEN POINT of the salary in words; that entry numbers its open points by no number)
7. Does the answer the director reads carry the BIN of the company? DEFAULT: no -- only the name of the company; the BIN stays out. -- to be confirmed by the process owner. (REQ-951, the OPEN POINT of the BIN of the company; that entry numbers its open points by no number)

## T-5184 -- HR people processes (REQ-953 and REQ-954, the rows BP-HR-31 and BP-HR-52)

8. Must the hiring step `personal_sheet` close only when the personal sheet of the candidate is saved? DEFAULT: no -- the server asks for no proof of the step today and the panel offers the form and the button of the step as they are; a server rule that closes the step only on a saved personal sheet is a separate slice. -- to be confirmed by the process owner. (REQ-953, open point 1)
9. Which fields of the personal sheet must be filled before the employee starts? DEFAULT: the four the server refuses a card without (the surname, the name, the gender and the status); the other fifteen stay optional, as the form of the card says today. -- to be confirmed by the process owner. (REQ-953, open point 2)
10. Which date is the leave balance of the employee card valid for? DEFAULT: the date of the read (today); the reader may ask for another date through the route with `as_of`. -- to be confirmed by the process owner. (REQ-954, open point 1)
11. Are the holidays inside an annual leave excluded from the leave days? DEFAULT: the count the built calculation gives, with the setting `leave.public_holidays` as it stands (excluded when the key is absent); the question is open in `docs/bp/hr/README.md` (open point 4) and is not answered by the owner. -- to be confirmed by the process owner. (REQ-954, open point 3)

## T-5185 -- HR working calendar (REQ-956, the rows BP-HR-92 and BP-HR-94)

12. Must the change log of a day carry the old and the new NAME of the day? DEFAULT: no -- the chain of a day carries the date, the kind and the state, so a rename is not visible in the log and the name of a day stays out of the audit line. -- to be confirmed by the process owner. (REQ-956, open point 1)
13. Does the company work six days a week, and how are the extra working days expressed? DEFAULT: the option C now -- a working Saturday is a `worked_instead` row of the calendar, and that kind exists on main; the tenant setting of the workdays (the option A) belongs to the WORKFLOW slice (p3) that switches the readers. -- to be confirmed by the process owner. (REQ-956, open point 2; `docs/bp/hr/h9-working-calendar.md` section 3.4 and section 12 point 1)
14. When do the timesheet and the leave count read the tenant's own calendar? DEFAULT: in the WORKFLOW slice (p3), at the nine call sites of section 7; until then the country rows decide, as they decide today. -- to be confirmed by the process owner. (REQ-956, open point 3; `docs/bp/hr/h9-working-calendar.md` section 7 and section 12 point 2)
15. Is there a country default of the working calendar for 2027 and later? DEFAULT: no file is written by these tasks -- the screen says that the country has no default for that year and the officer opens the company's own calendar for it. -- to be confirmed by the process owner. (REQ-956, open point 4; `docs/bp/hr/h9-working-calendar.md` section 12 point 3)
16. May a person with access to the official texts check the legal claims of the slice (the Labour Code articles on the working calendar, the leave and the personnel documents, and the ISO clauses) before a printed sheet names an article? DEFAULT: no article number is named anywhere in the entries, and the printed calendar names no article; the claims stay marked UNVERIFIED as the design pages mark them. -- to be confirmed by the process owner. (REQ-956, open point 5; REQ-953 open point 3; REQ-954 open point 4)
17. Must the log of a day of a year the company took over carry the take-over line of that year (`hr_calendar_year.taken_over`)? DEFAULT: no -- the log of a day answers the lines of THAT day and is empty for a day that came with the take-over; the take-over stays a fact of the year (the row of the year carries `taken_over_at` and `taken_over_by`). -- to be confirmed by the process owner. (REQ-956, open point 6)

## The UAT assumptions of the design pages h5 (leave), h7 (bonus and the director's open processes) and h9 (the working calendar)

18. Does the setting `leave.public_holidays` apply to all three leave types (annual paid, without pay, study)? DEFAULT: yes -- the setting applies to all three and the order prints one number of calendar days for every type. -- to be confirmed by the process owner. (`docs/bp/hr/h5-vacation.md` section 2 and section 9 point 2)
19. Does the accrual rate of the past months follow the CURRENT tenant setting `leave.days_per_year`? DEFAULT: yes -- the route recomputes every month when the setting changes and nothing is stored; a tenant that wants the old rate kept for the past months records a correction. -- to be confirmed by the process owner. (`docs/bp/hr/h5-vacation.md` section 3 and section 9 point 2; the same question as REQ-954 open point 2)
20. Does the director's print move the order to the state printed? DEFAULT: no -- the director prints through a read route that renders the same template and leaves the state as it was; moving the state is the Chief HR Officer's action. -- to be confirmed by the process owner. (`docs/bp/hr/h7-bonus-director-open-processes.md` section 2 and section 7 point 4)
21. Does a step that waits for another person's approval stay in the starter's list? DEFAULT: yes -- the step that waits for another approver stays in the starter's list with the current step named. -- to be confirmed by the process owner. (`docs/bp/hr/h7-bonus-director-open-processes.md` section 2 and section 7 point 4)
22. In which order does the director's list show the open processes? DEFAULT: oldest first. -- to be confirmed by the process owner. (`docs/bp/hr/h7-bonus-director-open-processes.md` section 7 point 4)
23. Does the company's own calendar win as a whole over the country default, so that one typed day does not silently drop the other holidays of the year? DEFAULT: yes (the decision D1 of the design page; the rules of the code of main). -- to be confirmed by the process owner. (`docs/bp/hr/h9-working-calendar.md` section 12 point 5)
24. Must the year be taken over before a day is typed into it? DEFAULT: yes (the decision D2; a day typed into a year that is not the company's own is refused with 422 `calendar_year_not_taken`). -- to be confirmed by the process owner. (`docs/bp/hr/h9-working-calendar.md` section 12 point 5)
25. May a substitute day off stand alone, and does a swap move both of its halves? DEFAULT: yes (the decision D3; the KZ default of 2026 records four moved days off and no `worked_instead` row). -- to be confirmed by the process owner. (`docs/bp/hr/h9-working-calendar.md` section 12 point 5)
26. Is the delete of a day refused for a year with a closed timesheet month, while the cancel keeps the row? DEFAULT: yes (the decision D5; the delete is refused with 422 `calendar_day_in_use` and the cancel keeps the row with the state cancelled). -- to be confirmed by the process owner. (`docs/bp/hr/h9-working-calendar.md` section 12 point 5)
