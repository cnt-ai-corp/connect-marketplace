// Seller panel customisations for this marketplace.
//
// The seller panel is the part of a marketplace most often shaped to fit —
// but shaping it should mean adding and removing, not rewriting. Register
// nav entries, slot widgets and table columns against the shared registries
// here, the same API distributed plugins use. Imported once from main.tsx,
// before the panel renders.
//
// Keep this file a map of what you added: the registrations live here, the
// implementations live in slots/, pages/, hooks/, tables/ and schemas/ — one file per
// resource, the same layout the seller panel uses internally. Translations go
// in locales/ and merge in with `i18n.addResourceBundle`.
//
// Example — add a card to the team screen and drop the built-in team entry
// from the navigation (the seller panel does not support new pages yet):
//
//   import { defineDashboardPlugin } from '@spree/seller-dashboard'
//   import { TeamAuditCard } from './slots/team-audit-card'
//
//   defineDashboardPlugin({
//     nav: { remove: ['team'] },
//     slots: {
//       'seller.team.after': [{ id: 'audit', component: TeamAuditCard }],
//     },
//   })
//
// Slots the built-in screens expose: `seller.team.actions`, `seller.team.after`,
// `seller.product.form_main`, `seller.product.form_sidebar`,
// `seller.product.media.form_fields`, `seller.product.media.actions`,
// `seller.product.variant.form_fields`, `seller.stock_location.form_fields`,
// `seller.package_type.form_fields`, `seller.order.form_sidebar`,
// `seller.payout.form_sidebar`, `seller.profile.form_main`,
// `seller.profile.form_sidebar`.
//
// `@spree/dashboard-core` and `@spree/dashboard-ui` are already installed —
// import hooks, providers and UI primitives straight from them.

import { i18n } from '@spree/dashboard-core'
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

import './connect-market/register'
