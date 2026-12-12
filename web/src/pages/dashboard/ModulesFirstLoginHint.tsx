/** T-4490: a first-login hint for a tenant administrator whose tenant has no product module yet.
 *  Shown only to a holder of ModulesManage (no new gate: D-277) when the installed list is read and holds none of the
 *  product modules. Three steps with links; plain words in en, ru, kk. */
import { Banner } from '@/components/ui/Banner'
import { Link } from 'react-router-dom'
import { P, useAccess } from '@/auth/access'
import { useInstalledModules } from '@/hooks/useInstalledModules'
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import { PRODUCT_MODULE_IDS } from '@/pages/admin/moduleLifecycle/moduleInstallInfo'

const hintMessages: Record<UiLocale, { title: string; step1: string; step2: string; step3: string }> = {
  en: {
    title: 'Your menu is almost empty. Three steps to see your modules:',
    step1: 'Install the modules you need',
    step2: 'Give yourself or a colleague the role of the module on Users',
    step3: 'Then the menu of the module appears',
  },
  ru: {
    title: 'Ваше меню почти пусто. Три шага, чтобы увидеть модули:',
    step1: 'Установите нужные модули',
    step2: 'Назначьте себе или коллеге роль модуля на экране «Пользователи»',
    step3: 'После этого меню модуля появится',
  },
  kk: {
    title: 'Мәзіріңіз дерлік бос. Модульдерді көру үшін үш қадам:',
    step1: 'Қажет модульдерді орнатыңыз',
    step2: '«Пайдаланушылар» экранында өзіңізге немесе әріптесіңізге модуль рөлін тағайындаңыз',
    step3: 'Содан кейін модуль мәзірі пайда болады',
  },
}

function Hint(): JSX.Element | null {
  const locale = useUiLocale()
  const { data } = useInstalledModules()
  if (!data) return null
  if (data.some((m) => PRODUCT_MODULE_IDS.includes(m.module_id))) return null
  const t = hintMessages[locale]
  return (
    <div className="lf-install-hint" data-testid="modules-first-login-hint">
      <Banner tone="info" title={t.title}>
        <ol>
          <li><Link to="/admin/module-lifecycle">{t.step1}</Link></li>
          <li><Link to="/admin/users">{t.step2}</Link></li>
          <li>{t.step3}</li>
        </ol>
      </Banner>
    </div>
  )
}

export function ModulesFirstLoginHint(): JSX.Element | null {
  const access = useAccess()
  if (!access.isReady || !access.can(P.ModulesManage)) return null
  return <Hint />
}
