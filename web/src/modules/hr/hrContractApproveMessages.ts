/** The words of the contract approval on the hiring panel (the gap analysis P-13, BP-HR-32), en/ru/kk.
 *  The file is its own so that a sibling task does not write into the same lines of the shared catalogue.
 *  It is spread into `hrMessages`. The ru and kk texts are a machine draft: docs/design-system/language-switch.md
 *  lists them for a native check. */
export const hrContractApproveMessages: Record<'en' | 'ru' | 'kk', Record<string, string>> = {
  en: {
    'hr.hiring.contractApprove.title': 'Approve the contract',
    'hr.hiring.contractApprove.hint': 'Approval gives the contract its number and posts it to the contract register.',
    'hr.hiring.contractApprove.submit': 'Approve the contract',
    'hr.hiring.contractApprove.done': 'The contract is approved. Its number is {number}.',
    'hr.hiring.contractApprove.approved': 'The contract is approved and posted to the register.',
    'hr.hiring.contractApprove.loadError': 'The contract of the hiring could not be read.',
    'hr.hiring.contractApprove.missing': 'The contract of this hiring was not found.',
    'hr.hiring.contractApprove.failed': 'The contract could not be approved. Try again.',
    'hr.hiring.contractApprove.refusal.contract_already_approved': 'The contract is already approved.',
  },
  ru: {
    'hr.hiring.contractApprove.title': 'Утвердить договор',
    'hr.hiring.contractApprove.hint': 'Утверждение присваивает договору номер и вносит его в реестр договоров.',
    'hr.hiring.contractApprove.submit': 'Утвердить договор',
    'hr.hiring.contractApprove.done': 'Договор утверждён. Его номер: {number}.',
    'hr.hiring.contractApprove.approved': 'Договор утверждён и внесён в реестр.',
    'hr.hiring.contractApprove.loadError': 'Не удалось прочитать договор найма.',
    'hr.hiring.contractApprove.missing': 'Договор этого найма не найден.',
    'hr.hiring.contractApprove.failed': 'Не удалось утвердить договор. Повторите попытку.',
    'hr.hiring.contractApprove.refusal.contract_already_approved': 'Договор уже утверждён.',
  },
  kk: {
    'hr.hiring.contractApprove.title': 'Шартты бекіту',
    'hr.hiring.contractApprove.hint': 'Бекіту шартқа нөмір береді және оны шарттар тізіліміне енгізеді.',
    'hr.hiring.contractApprove.submit': 'Шартты бекіту',
    'hr.hiring.contractApprove.done': 'Шарт бекітілді. Нөмірі: {number}.',
    'hr.hiring.contractApprove.approved': 'Шарт бекітіліп, тізілімге енгізілді.',
    'hr.hiring.contractApprove.loadError': 'Жалдау шартын оқу мүмкін болмады.',
    'hr.hiring.contractApprove.missing': 'Бұл жалдаудың шарты табылмады.',
    'hr.hiring.contractApprove.failed': 'Шартты бекіту мүмкін болмады. Қайталап көріңіз.',
    'hr.hiring.contractApprove.refusal.contract_already_approved': 'Шарт бұрыннан бекітілген.',
  },
}
