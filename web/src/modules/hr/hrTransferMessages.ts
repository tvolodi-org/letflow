/** The words of the transfer order (the gap analysis P-10, BP-HR-81; the design
 *  `docs/bp/hr/h8-order-transfer.md` 3.1 and 3.3), en/ru/kk.
 *  The file is its own so that a task of the module that adds its own words does not write into the
 *  same lines of the shared catalogue (the gap analysis `docs/bp/hr-gap-analysis.md`, section 2). It
 *  is spread into `hrMessages`, so the screen reads it from the catalogue of the module.
 *  The label of the kind itself (`hr.orders.kind.transfer`) is the one of the register, so the kind
 *  looks the same everywhere it is shown.
 *  The ru and kk texts are a machine draft: docs/design-system/language-switch.md lists them for a
 *  native check. */
const en: Record<string, string> = {
  'hr.transfer.section': 'Transfer',
  'hr.transfer.field.newUnit': 'New unit',
  'hr.transfer.field.newPosition': 'New position',
  'hr.transfer.field.fromDate': 'The date the move begins',
  'hr.transfer.chooseUnit': 'Choose a unit',
  'hr.transfer.noPosition': 'No position',
  'hr.transfer.unitsUnavailable': 'The units of the company could not be read.',
  'hr.transfer.positionsUnavailable': 'The positions of the company could not be read.',
  'hr.transfer.unitsTruncated': 'The list of the units is cut: it shows a part of the units of the company.',
  'hr.transfer.positionsTruncated':
    'The list of the positions is cut: it shows a part of the positions of the company.',
  'hr.transfer.dateRequired': 'Write the date the move begins.',
  'hr.order.refusal.unit_inactive': 'That unit is retired.',
  'hr.order.refusal.position_inactive': 'That position is retired.',
  'hr.order.refusal.position_not_in_unit': 'That position belongs to another unit.',
  'hr.order.refusal.transfer_no_change':
    'The transfer changes nothing: the employee is already in that unit and in that position.',
}

const ru: Record<string, string> = {
  'hr.transfer.section': 'Перевод',
  'hr.transfer.field.newUnit': 'Новое подразделение',
  'hr.transfer.field.newPosition': 'Новая должность',
  'hr.transfer.field.fromDate': 'Дата начала перевода',
  'hr.transfer.chooseUnit': 'Выберите подразделение',
  'hr.transfer.noPosition': 'Без должности',
  'hr.transfer.unitsUnavailable': 'Не удалось прочитать подразделения компании.',
  'hr.transfer.positionsUnavailable': 'Не удалось прочитать должности компании.',
  'hr.transfer.unitsTruncated': 'Список подразделений обрезан: показана только часть подразделений компании.',
  'hr.transfer.positionsTruncated': 'Список должностей обрезан: показана только часть должностей компании.',
  'hr.transfer.dateRequired': 'Укажите дату начала перевода.',
  'hr.order.refusal.unit_inactive': 'Это подразделение упразднено.',
  'hr.order.refusal.position_inactive': 'Эта должность упразднена.',
  'hr.order.refusal.position_not_in_unit': 'Эта должность относится к другому подразделению.',
  'hr.order.refusal.transfer_no_change':
    'Перевод ничего не меняет: работник уже работает в этом подразделении и на этой должности.',
}

const kk: Record<string, string> = {
  'hr.transfer.section': 'Ауыстыру',
  'hr.transfer.field.newUnit': 'Жаңа бөлім',
  'hr.transfer.field.newPosition': 'Жаңа лауазым',
  'hr.transfer.field.fromDate': 'Ауыстырудың басталу күні',
  'hr.transfer.chooseUnit': 'Бөлім таңдаңыз',
  'hr.transfer.noPosition': 'Лауазымсыз',
  'hr.transfer.unitsUnavailable': 'Компанияның бөлімдерін оқу мүмкін болмады.',
  'hr.transfer.positionsUnavailable': 'Компанияның лауазымдарын оқу мүмкін болмады.',
  'hr.transfer.unitsTruncated': 'Бөлімдер тізімі қысқартылған: компанияның бөлімдерінің бір бөлігі көрсетілген.',
  'hr.transfer.positionsTruncated':
    'Лауазымдар тізімі қысқартылған: компанияның лауазымдарының бір бөлігі көрсетілген.',
  'hr.transfer.dateRequired': 'Ауыстырудың басталу күнін жазыңыз.',
  'hr.order.refusal.unit_inactive': 'Бұл бөлім таратылған.',
  'hr.order.refusal.position_inactive': 'Бұл лауазым таратылған.',
  'hr.order.refusal.position_not_in_unit': 'Бұл лауазым басқа бөлімге жатады.',
  'hr.order.refusal.transfer_no_change':
    'Ауыстыру ештеңе өзгертпейді: қызметкер осы бөлімде осы лауазымда тұр.',
}

export const hrTransferMessages = { en, ru, kk }
