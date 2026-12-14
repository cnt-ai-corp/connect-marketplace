// Dashboard customizations for this store.
//
// Register nav entries, routes, slot widgets, and table columns against the
// shared registries — the same API distributed plugins use. Imported once
// from main.tsx, before the dashboard renders.
//
// Keep this file a map of what you added: the registrations live here, the
// implementations live in pages/, hooks/, tables/ and schemas/. See the
// README for what belongs where.
//
// Example:
//
//   import { defineDashboardPlugin } from '@spree/dashboard'
//   import { AnalyticsPage } from './pages/analytics'
//
//   defineDashboardPlugin({
//     nav: [{
//       key: 'analytics',
//       label: i18n.t('admin.analytics.nav'),
//       path: '/analytics',
//       position: 650,
//     }],
//     routes: [{ key: 'analytics', path: '/analytics', component: AnalyticsPage }],
//   })
//
// Docs: https://spreecommerce.org/docs/developer/dashboard/customization/quickstart

import { i18n } from '@spree/dashboard'
import cmAr from '../../../deploy/connect-market/dashboard-brand/locales/ar.json'
import cmDe from '../../../deploy/connect-market/dashboard-brand/locales/de.json'
import cmEn from '../../../deploy/connect-market/dashboard-brand/locales/en.json'
import cmEs from '../../../deploy/connect-market/dashboard-brand/locales/es.json'
import cmFr from '../../../deploy/connect-market/dashboard-brand/locales/fr.json'
import cmJa from '../../../deploy/connect-market/dashboard-brand/locales/ja.json'
import cmPl from '../../../deploy/connect-market/dashboard-brand/locales/pl.json'
import cmRu from '../../../deploy/connect-market/dashboard-brand/locales/ru.json'
import cmVi from '../../../deploy/connect-market/dashboard-brand/locales/vi.json'
import cmZhCN from '../../../deploy/connect-market/dashboard-brand/locales/zh-CN.json'
import en from './locales/en.json'

// Merges your `admin.*` keys into the dashboard's namespace without dropping
// its own. Add a bundle per locale you ship.
i18n.addResourceBundle('en', 'translation', en, true, true)

// Connect Market brand text overrides every shipped locale.
const connectMarketLocales = {
  ar: cmAr,
  de: cmDe,
  en: cmEn,
  es: cmEs,
  fr: cmFr,
  ja: cmJa,
  pl: cmPl,
  ru: cmRu,
  vi: cmVi,
  'zh-CN': cmZhCN,
}
for (const [code, bundle] of Object.entries(connectMarketLocales)) {
  i18n.addResourceBundle(code, 'translation', bundle, true, true)
}
