# HR specification: questions to the owner (round 1)

Task T-4120, owner handoff D-261, 5 Dec 2026. Author: the business analyst.

**How to answer.** Every question has a recommended answer (**Rec.**) and a one-line reason. "Yes" means "take my recommendation". Answer only what you want to change. Nothing is decided here: every open point is a question. Nothing is built before the answers and the PM's word.

**Marks for outside facts.** *verified* = the source was opened (named in the line). *UNVERIFIED* = from memory or inference; to be checked before it goes into a form.

**Personal data.** The example documents hold real people's data. This page uses only invented values ("Employee A, personal number 000000") and names documents by kind.

Sources read: the owner's draft (`sss/hr/hr.sss.md`), the PM's review (`hr-sss-draft-review.md`), decisions D-233, D-239, D-245, D-261, the proposal `draft-hr-module-flat-company.md`, and the 15 example documents (section 11).

---

## 0. Scope and shape (the PM's seeds 1, 2, 4, 8)

**Q1. Where does HR run?** The draft's folder says "for SSS", but D-239 and D-245 say HR is its own module in its own tenant.
Rec.: yes, HR lives in its own tenant for this company; the stock tenant is not touched. Reason: D-239/D-245 already say so; the draft's title is only a folder name.

**Q2. One role name.** The draft says "Chief HR Officer", D-245 says "HRM-Officer".
Rec.: use HRM-Officer everywhere; the person (the Chief Accountant) holds it as an extra role. Reason: one name per role.

**Q3. Does the same person also need accounting rights in the HR tenant?**
Rec.: no. HR holds HR data only; accounting stays where it is. Reason: smaller rights, simpler audit. Say "yes" if she must see pay amounts in HR.

**Q4. Is payroll in scope?** D-245 says pay is by worked days, so the timesheet feeds pay.
Rec.: first slice = employees, documents and timesheet only; payroll (gross, tax, pension, per diem, vacation pay) stays outside, but orders may carry the amounts as text typed by hand. Reason: payroll is a separate large module.

**Q5. Who else uses HR?** The draft says one person executes everything.
Rec.: one HRM-Officer user plus the company's director as a read-only reader of orders waiting for signature; nobody else. Reason: the orders are signed by the director on paper (examples show a signature line), so he needs a view, not an editor. Say if the director must sign in the system.

**Q6. Out of the first slice (the PM's seed 8):** transfer between units or positions, change of salary, change of contract terms, recruiting, appraisals.
Rec.: list them as later processes; do not specify them now. Reason: not in the draft.

**Q7. How many employees today and in a year?** D-245 says about 10.
Rec.: plan for up to 50 employees, 500 orders a year. Reason: sizes lists and numbering; a guess to confirm.

**Q8. Is there a staff table (positions with vacancies, salary grade)?**
Rec.: no. A position is a name taken from the organisation structure. Reason: a company of 10 does not keep one.

## 1. Hiring (5 steps)

The draft lists: application, labour contract, hiring order, tax-deduction statement, personal sheet.

**Q9. Order of the steps.** The draft's order is application, contract, order, tax statement, personal sheet. In the examples the order cites the contract number and date.
Rec.: application, contract, order, tax statement, personal sheet as listed; the order step needs the contract to exist first. Reason: the order's "basis" line is the contract.

**Q10. May a step be skipped or done out of order?**
Rec.: every step can be marked "not needed" with a reason (for example no tax deductions asked); the process is finished when each step is done or marked not needed. Reason: real hiring is irregular, but the system should still lead her.

**Q11. Is the job application printed empty or prefilled?** Draft: both.
Rec.: both for every form (the draft's own rule); an empty form carries no employee data and no number. Reason: she hands it to the candidate to fill by hand.

**Q12. Probation (the PM's seed 5).** The hiring order in the examples already states a probation period (length and dates). A separate probation order and a probation notice also exist (section 5).
Rec.: probation is a field of the hiring step (length in months, start, end; none allowed); a later "probation passed" or "probation failed" is a step of the process, not a separate unlinked document. Reason: it ends in hiring confirmed or dismissal.

**Q13. What does the draft's "probation order" really mean?** The file with probation in its name is, by its text, a dismissal order for a negative probation result, not an order setting probation. The PM's review also says "probation notification" separately.
Rec.: treat it as dismissal type "negative probation result" (section 5); no document "order on probation" exists. Please confirm, or name the document that sets probation.

**Q14. Contract numbering.** The examples number the contract in two ways ("08" in one place, "8" in another).
Rec.: one number per contract, stored as a number, printed with the same leading zeros everywhere. Reason: a contract and the orders citing it must agree.

**Q15. Fixed-term or open-ended contracts?**
Rec.: both, with an end date only for fixed-term. Reason: the Labour Code distinguishes them; not shown in the draft. UNVERIFIED which clauses the contract template needs; need her contract text.

**Q16. Salary on the contract and order.** The order writes the gross amount in digits and words.
Rec.: the amount is typed once on the hiring step and reused by contract and order; words are generated. Reason: avoids a mismatch between two documents. Payroll itself stays out (Q4).

**Q17. Employee's own data at hiring.** The personal sheet needs birth date, place, document, citizenship, address, family data and so on.
Rec.: the data is entered once on the employee card at the personal-sheet step and reused by every later document. Reason: no retyping.

**Q18. Tax-deduction statement.** The example is the Ministry's form (it states: annex 1 to the order of the Minister of Finance of the Republic of Kazakhstan of 1 Feb 2018 No. 102; *verified*, read from the example itself; whether this form is still in force is UNVERIFIED).
Rec.: print it prefilled with employer and employee names and the empty tick boxes, because the employee ticks and signs it; the ticks are not stored. Reason: the choices belong to the employee. Alternative: store the ticks.

**Q19. Who is the employer's signer on documents?** The examples show an order signed by the director, and another document (the notice) names a different person as director.
Rec.: the signer's name and position come from the Company record; the signer is one field with a date range, not typed on each document. Please say who the signer is now and whether a deputy or proxy signs sometimes.

**Q20. Where does an employee's org unit come from?** The draft says the hiring document writes a record placing the employee in an org unit.
Rec.: the hiring order, when approved, writes "Employee A is in unit U, position P, from date D"; dismissal closes it with an end date. This is the history of assignments. Reason: reports ask who worked where on a date.

## 2. Timesheet

**Q21. Time types (the PM's seed 3).** The draft names working, business trip, illness, vacation; the processes add weekend work, overtime; the Kazakh timesheet form and the Labour Code have more.
Rec.: start with these types: working day, day off, public holiday, business trip, annual paid leave, sick leave, leave without pay, weekend or holiday work, overtime, absence without reason, study leave; add others only on her list. UNVERIFIED against the form (see Q22).

**Q22. Which form is the timesheet?** The draft says "find the standard form for Kazakhstan". I did not open a public source yet; a timesheet form with letter codes (the Russian "T-13" family) exists, the Kazakh equivalent is UNVERIFIED.
Rec.: I find the current Kazakhstan form with its codes and send you the link and a copy of its layout for approval before specifying; it is also asked of your wife (В4).

**Q23. How is a timesheet filled?** Two ways: by hand day by day, or derived from orders (vacation, trip, weekend work, overtime) plus the working calendar, with the officer correcting.
Rec.: derived from approved orders and absences, then the officer corrects and "closes" the month. Reason: the draft says documents generate the timesheet records.

**Q24. Working calendar.** A derived timesheet needs weekends and public holidays of Kazakhstan, transfers of working days, and the company's work schedule (five-day, eight-hour).
Rec.: one schedule for the whole company (5 days, 8 hours, Mon-Fri); public holidays and transfers entered once per year by the HRM-Officer. UNVERIFIED who publishes transfers; she can enter them from the government decree.

**Q25. Partial days.** The overtime example has fractional hours (like "4,48 hours").
Rec.: store hours as a number with two decimals; ask her what the "48" means (minutes or hundredths). Reason: a possible 4h48 versus 4.48 confusion. This is a question to her (В7).

**Q26. Weekend work and overtime orders.** In the examples weekend work lists several dates with hours each; overtime has one date and hours and the employee's consent as basis; pay is "1.5 times".
Rec.: one order may list several dates; "consent of employee" is a typed basis field; the pay multiplier is typed text, not calculated. Reason: payroll is out of scope.

**Q27. Business trip.** The example order has destination, dates, purpose, daily allowance and expense lines.
Rec.: capture destination, purpose, dates, number of days (calendar days between dates, counted by the system), allowance rate typed. Expense report and travel certificate are later. Please confirm.

**Q28. Month close.** After the officer closes a month, may she change it?
Rec.: yes, only by "reopening" with a reason written to the history. Reason: pay depends on it.

**Q29. Who receives the timesheet?** The draft says only "print".
Rec.: print for signature of the officer and the director; export to a file is later. Say if accounting needs a file now.

## 3. Vacation

**Q30. Two steps.** Draft: application, then order.
Rec.: yes. An approved order writes vacation days to the timesheet (Q23). Reason: as drafted.

**Q31. Vacation types.** The example is the annual paid leave.
Rec.: first slice: annual paid leave, leave without pay, study leave. Other leaves (maternity, care of a child) later. UNVERIFIED which of these she issues.

**Q32. Vacation balance (the PM's seed 6).** Without it nobody knows the days left; the dismissal example pays compensation for unused days.
Rec.: yes, in scope: days earned per working month, days taken, days left per employee. The rule of earning (days per year) comes from her (В5). Reason: dismissal compensation needs it.

**Q33. Calendar versus working days.** The examples count calendar days.
Rec.: calendar days, as in the examples; whether holidays inside the leave are excluded is asked of her (В5).

**Q34. Vacation approval by whom?** The draft: one officer fills, approves, prints.
Rec.: the officer prepares; the director signs the printed order. The system does not model the signature (Q5). The order is "approved" when the officer marks it signed.

**Q35. Vacation overlap.** May two employees be on leave at once?
Rec.: allow, show a warning only. Reason: a company of 10; the rule is the director's.

## 4. Dismissal

**Q36. Dismissal types.** The draft gives "by mutual agreement" and says more will come.
Rec.: build one process with a "type" field; first slice types: by agreement of the parties and negative probation result (Q13), because both appear in the examples; others (employee's own wish, end of term) wait for the owner's list. The article of the Labour Code printed on the order depends on the type; the examples cite articles 34, 37, 49 and 52 (as quoted in the examples; their correctness is UNVERIFIED).

**Q37. The two example dismissal orders carry the same number.** That looks like two variants of one order, not two real orders.
Rec.: treat as two variants; confirm.

**Q38. Dismissal steps.** The draft: application, order. For the probation case the examples show a notice instead of an employee's application.
Rec.: the first step depends on type: employee's application, or the employer's notice; then the order. Reason: seen in the examples.

**Q39. Compensation for unused vacation.** The dismissal order states the number of days and, in one example, the amount.
Rec.: the system proposes the days from the balance (Q32); the amount is typed by hand (payroll out of scope).

**Q40. After dismissal.** The employee leaves the unit and the active list; the card stays.
Rec.: data is kept and read-only. How long it must be kept by law is a question for her (В9). UNVERIFIED.

**Q41. Notice period.** The probation notice cites a statutory notice.
Rec.: the officer enters the last working day; the system does not calculate the period. Reason: the rule depends on type and is UNVERIFIED.

**Q42. Can a dismissal be cancelled or corrected?** A mistake in the last day.
Rec.: by a corrected order that cancels the earlier one; the earlier is kept, marked cancelled. Reason: audit.

## 5. Documents outside processes (the draft's "unlinked documents")

**Q43. Which documents are unlinked?** The draft names the bonus order and the "probation order" (see Q13). The examples also show weekend work, overtime and business trip, which the draft puts under the timesheet.
Rec.: unlinked = the bonus order only, plus any later one. Probation is inside hiring/dismissal (Q12, Q13).

**Q44. Where do unlinked documents live?** Draft: on the employee card screen.
Rec.: a tab "Documents" on the card listing every document of that employee (linked and unlinked), with a button "New document" showing the unlinked kinds. Reason: she finds everything on one page.

**Q45. A bonus order has several employees and amounts** (the example lists four people).
Rec.: one order can list several employees, each with an amount typed; each employee's card shows the order. Reason: seen in the example.

**Q46. A bonus order's basis** (the example cites a founder's decision).
Rec.: free text. Reason: no list is known.

**Q47. Printing someone else's template.** Does she want to upload her own Word template and fill it, or accept our templates?
Rec.: our templates, built from the examples and shown to her for approval. Reason: simpler and safe.

## 6. Orders: numbering, registers, language, forms

**Q48. Numbering series (the PM's seed 7).** The examples carry numbers with letters: one for trip orders, one for personnel matters (bonus, vacation, overtime, weekend), one for hiring and dismissal ("LS" marks).
Rec.: three series: letter P (business trip), K (other personnel orders), L/S (hiring, dismissal); each restarts every calendar year, two digits, leading zero ("01-P"). UNVERIFIED: in the examples the K and L/S numbers look like one running count; see В2.

**Q49. Can the officer change a number?** 
Rec.: no; the system assigns the next number when the order is approved; a gap can be reserved with a reason. Reason: legal registers do not allow holes without a reason.

**Q50. Registers (журналы).** Orders normally go in an order register; contracts in a contract register; vacations in a vacation log.
Rec.: the system shows each as a printable list: order register per series, contract register, vacation schedule. Which journals the law requires of a private employer is UNVERIFIED (В3).

**Q51. Language of printed forms (the PM's seed 9).** The examples have a bilingual header (Kazakh and Russian) and a Russian body.
Rec.: Russian body with the bilingual header, as in the examples; Kazakh body later. Reason: D-234 sets Russian first.

**Q52. The signature and acknowledgement block.** The examples end with the director's signature and an "employee acquainted" line with date.
Rec.: printed empty; the signature and the date are handwritten; nothing stored. Reason: no electronic signature is planned.

**Q53. Does a printed order carry a stamp or QR?** 
Rec.: no. Reason: not in the examples.

**Q54. Document states (the PM's seed 10).** Draft: filled, approved, printed, closed.
Rec.: draft, approved, printed, closed, cancelled. "Approved" fixes the number and writes the records (Q20, Q23); a printed document cannot be edited, only cancelled. Reason: a printed number is a number given out.

**Q55. "The system proposes the next step".**
Rec.: after "closed", the screen shows the next step of the process with one button, and a list "my open processes" on the home page. Reason: the draft's aim.

**Q56. Two employees at once.** May the officer have several hiring processes open?
Rec.: yes. Reason: obvious.

## 7. Data protection and permissions

**Q57. Which personal data is kept?** The personal sheet and tax form cover birth date and place, gender, citizenship, document, tax number, address, family, education, pensioner and disability status.
Rec.: keep what the personal sheet needs, nothing else. The tax number (IIN) and document number are stored encrypted and shown masked (the last four characters), revealed only by an explicit action that is logged. Reason: PM review section 3; the tax number is the most sensitive.

**Q58. Who sees personal data?**
Rec.: the HRM-Officer only; a tenant administrator does not get it by default; every read of a protected field and every change is logged. Reason: D-239, D-245 and the PM's page.

**Q59. May an employee see their own data?** The PM's page says yes.
Rec.: not in the first slice (the employee has no login). Later.

**Q60. Documents with data in files** (scans of passports, certificates).
Rec.: out of the first slice; no scans stored. Reason: higher risk.

**Q61. Retention and deletion.** After dismissal and the legal retention period, what happens?
Rec.: a manual "erase personal data" action by the officer, logged; the retention period is asked of her (В9). UNVERIFIED which periods apply.

**Q62. Backup and export.** May the officer export all data?
Rec.: no export in the first slice except printing. Reason: less leakage.

**Q63. Test data.** For tests and the demo.
Rec.: invented employees only; never a copy of the real documents. Reason: the PM's rule.

## 8. Further unclear points the BA found

**Q64. Company data.** The draft says company data come from the Company entity. The orders carry a legal name, tax number, address, director and a bilingual header.
Rec.: one Company record with these fields; the header is generated. Please confirm that all four examples' header is the same for every order.

**Q65. The order text itself.** Some order texts cite the article of the Labour Code and the law's date.
Rec.: the text templates are fixed per order kind with a few blanks; the article lines are part of the template, so a change of law is a template change. UNVERIFIED that every article cited is current.

**Q66. Employee identity.** Is there a personnel number?
Rec.: yes; assigned at hiring by one counter; the org module's "employee code" is the same field. Reason: the org module already has this code (read in the PM's page).

**Q67. Gender and the language of endings.** Russian orders decline by gender (for example "acquainted: m/f").
Rec.: gender is stored on the card and the template picks the ending. Reason: appears in the examples.

**Q68. Name forms.** The orders use the full name in the nominative and a short form ("Surname I.O.") in titles.
Rec.: stored as separate fields (surname, name, patronymic); both forms generated. Reason: otherwise they drift apart.

**Q69. Two employees with the same name.** 
Rec.: the personnel number tells them apart; a warning on a same-name hiring.

**Q70. Part-time and two positions.** 
Rec.: out of the first slice. Say if you have such people.

**Q71. Currency and amounts in words.** Amounts are in tenge, in digits and words, in Russian.
Rec.: tenge only; words generated in Russian. Reason: the examples.

**Q72. Time zone and dates.** 
Rec.: Almaty time; dates printed as "02 February 2026" in Russian words (as the examples). Reason: matches the examples.

**Q73. The same order for several employees.** (bonus yes, trip: one example has one person.)
Rec.: only bonus and (later) holiday-work orders take a list; others are for one person.

**Q74. Mobile use.** 
Rec.: web on a computer only; mobile later. Reason: printing is the main use.

**Q75. Sample data for the demo tenant.** May I design demo data from invented people?
Rec.: yes, 5 invented employees.

---

## 9. For the owner's wife (RUSSIAN): questions only she can answer

Рекомендация (**Рек.**) — как я предлагаю по умолчанию; ответьте «да» или поправьте.

**В1. Формы.** Нужны ли вам именно эти образцы для каждого документа (заявление о приёме, трудовой договор, приказы о приёме, об отпуске, о командировании, о выходном дне, о сверхурочной работе, о премировании, о расторжении, уведомление, личный листок, заявление о налоговых вычетах)? Есть ли документы, которые вы оформляете, но которых нет в папке (график отпусков, приказ об изменении оклада, справка с места работы)?
Рек.: берём только те, что в папке; остальные — позже.

**В2. Нумерация приказов.** В образцах есть номера с буквами: «П» (командировки), «К» (прочие кадровые), «Л/С» (приём и увольнение). Это три отдельные нумерации или один общий счётчик за год? Начинается ли номер с 01 каждый год? Как вы нумеруете, если приказ отменили?
Рек.: три серии, каждая с 01 каждый год.

**В3. Журналы и реестры.** Какие журналы вы ведёте (приказов по личному составу, трудовых договоров, учёта отпусков, трудовых книжек, командировок)? Кто их проверяет?
Рек.: журнал приказов по каждой серии, журнал договоров; остальное — позже. Что обязательно для частного работодателя — не проверено (UNVERIFIED).

**В4. Табель.** Какую форму табеля вы сейчас используете (на бумаге, в Excel, в 1С)? Какие буквенные или цифровые коды вы ставите?
Рек.: форма и коды по текущему образцу Республики Казахстан; я пришлю ссылку и макет до начала работы (не проверено).

**В5. Остаток отпуска.** Сколько дней отпуска в год положено вашим сотрудникам, как вы считаете накопление (по дням или по месяцам), считаете ли календарные дни, исключаете ли праздничные дни внутри отпуска? Как считаете компенсацию при увольнении?
Рек.: календарные дни, накопление помесячно, остаток показывается на карточке сотрудника.

**В6. Коды времени.** Нужны ли коды: работа, командировка, ежегодный отпуск, отпуск без оплаты, больничный, выходной, праздник, работа в выходной, сверхурочная, прогул, учебный отпуск, простой? Чего не хватает?
Рек.: такой список (как в В4).

**В7. Сверхурочные часы.** В образце написано «4,48 часа». Это 4 часа 48 минут или 4,48 в десятичной записи? Как вы хотите хранить: в часах и минутах или десятичными?
Рек.: часы с двумя знаками после запятой.

**В8. Кто подписывает.** Приказы подписывает генеральный директор; в одном образце уведомление называет директором другого человека. Кто сейчас подписант, бывает ли заместитель или доверенное лицо?
Рек.: один подписант в данных компании, его можно сменить с даты.

**В9. Хранение личных дел.** Сколько и какие документы вы храните после увольнения и на какой срок? Нужно ли удалять личные данные по истечении срока?
Рек.: данные остаются, доступ только вам; ручное удаление после срока (не проверено).

**В10. Уведомление об испытательном сроке.** Это документ о расторжении при отрицательном результате испытательного срока, а не приказ об установлении срока? Есть ли у вас отдельный документ об успешном окончании срока?
Рек.: да, это расторжение; об успешном окончании документа нет.

**В11. Налоговые вычеты.** Хранить ли в системе отметки работника по вычетам или только печатать форму для заполнения от руки?
Рек.: только печатать.

## 10. Where the PM's 10 seeds are covered

1 tenant: Q1. 2 role name: Q2, Q3. 3 time types: Q21, Q22, В4, В6. 4 payroll: Q4. 5 probation notice: Q12, Q13, В10. 6 vacation balance: Q32, В5. 7 numbering and register: Q48-Q50, В2, В3. 8 transfers and salary change: Q6. 9 language: Q51. 10 approval and states: Q5, Q34, Q54. The PM's section 3 (personal data): Q57-Q63. Section 4 (typos): the draft's misspelling of the word "statement" in the hiring list is fixed in the specification; "which register": Q20.

BA's further finds (not in the 10 seeds): Q9, Q10, Q13, Q14, Q16, Q19, Q25, Q37, Q38, Q41, Q42, Q45, Q49, Q64-Q75. The most important finds: the file called "probation order" is by its text a dismissal order (Q13), and the two dismissal examples share one number (Q37).

## 11. What I read

The 15 example documents, by kind and count (read in place, converted to text only inside the step's scratch folder, nothing copied):

| Kind | Count |
|---|---|
| Order on a business trip | 1 |
| Order on work on a day off and holiday | 1 |
| Order on overtime | 1 |
| Order on a bonus (several employees) | 1 |
| Order on annual paid leave | 1 |
| Order on hiring (with probation term) | 1 |
| Order on dismissal by agreement of the parties | 1 |
| Order on dismissal for a negative probation result | 1 |
| Employer's notice about dismissal for a negative probation result | 1 |
| Application for hiring (blank form) | 1 |
| Application for leave | 1 |
| Application for dismissal | 1 |
| Labour contract | 1 |
| Personal (HR) sheet, blank bilingual form | 1 |
| Tax-deduction statement (Ministry form) | 1 |
| **Total** | **15** |

Not every old-format file could be converted to clean text: for the four Word-97 files only the visible text fragments were read (application kinds and the personal sheet); their exact field lists are to be re-read at specification time. Also read: the draft (61 lines), the PM review (10 points), decisions D-233, D-239, D-245, D-261, and the HR proposal page.

External facts: the Ministry-form citation of the tax statement is *verified* from the example itself, not from the Ministry's site; the timesheet form, the retention periods, the Labour Code articles and the vacation rules are UNVERIFIED and are marked where used.
