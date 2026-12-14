// Changes to upstream panel code, made at build time so the upstream files stay untouched.
// Every piece must occur exactly once, otherwise the build fails. `append` adds imports and code
// to the end of the file, so bare package names resolve from the upstream file's own folder.
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const here = path.dirname(fileURLToPath(import.meta.url))
const statusWords = JSON.stringify(path.join(here, 'status-words.mjs').split(path.sep).join('/'))

const DATE_LOCALE_IMPORT =
  "import { activeDateLocale as cmDateLocale } from '@spree/dashboard-ui/lib/date-locale'"
const I18N_IMPORT = "import cmI18n from 'i18next'"

// Validation messages follow the page language. zod reads this setting when it checks a value,
// so it also covers schemas that were built when the panel loaded.
const ZOD_LOCALE = `
import { z as cmZod } from 'zod'
import {
  ar as cmZodAr,
  de as cmZodDe,
  en as cmZodEn,
  es as cmZodEs,
  fr as cmZodFr,
  ja as cmZodJa,
  pl as cmZodPl,
  ru as cmZodRu,
  vi as cmZodVi,
  zhCN as cmZodZhCN,
} from 'zod/locales'
const cmZodLocales = {
  ar: cmZodAr, de: cmZodDe, en: cmZodEn, es: cmZodEs, fr: cmZodFr,
  ja: cmZodJa, pl: cmZodPl, ru: cmZodRu, vi: cmZodVi, 'zh-CN': cmZodZhCN,
}
function cmApplyZodLocale(code) {
  cmZod.config((cmZodLocales[code] ?? cmZodLocales[code?.split('-')[0]] ?? cmZodEn)())
}
cmApplyZodLocale(i18n.language)
i18n.on('languageChanged', cmApplyZodLocale)
`

export const SOURCE_SWAPS = [
  // The language a person starts with when they have no saved choice.
  {
    suffix: '/dashboard-core/src/lib/i18n.ts',
    pieces: [
      ["return storedLocale() || 'en'", "return storedLocale() || 'ru'"],
      ["if (current !== 'en') reloadSoon()", "if (current !== 'ru') reloadSoon()"],
      ["isUiLocale(stored) ? stored : 'en'", "isUiLocale(stored) ? stored : 'ru'"],
    ],
    append: ZOD_LOCALE,
  },
  // Same start language here, or an account that saved English would stay in Russian on a new device.
  {
    suffix: '/dashboard-core/src/providers/auth-provider.tsx',
    pieces: [
      [
        "(localStorage.getItem(ADMIN_LOCALE_STORAGE_KEY) ?? 'en')\n        : 'en'",
        "(localStorage.getItem(ADMIN_LOCALE_STORAGE_KEY) ?? 'ru')\n        : 'ru'",
      ],
    ],
  },
  {
    suffix: '/seller-dashboard/src/components/account-dialog.tsx',
    pieces: [["? active : 'en'", "? active : 'ru'"]],
  },
  {
    suffix: '/dashboard/src/components/spree/profile-dialog.tsx',
    pieces: [["? active : 'en'", "? active : 'ru'"]],
  },

  // Dates in the page language.
  {
    suffix: '/dashboard-core/src/lib/formatters.ts',
    pieces: [
      ["timezone, 'PPP p')", "timezone, 'PPP p', { locale: cmDateLocale() })"],
      ["timezone, 'PP')", "timezone, 'PP', { locale: cmDateLocale() })"],
    ],
    append: DATE_LOCALE_IMPORT,
  },
  {
    suffix: '/dashboard/src/components/spree/tax-exemption-certificates-card.tsx',
    pieces: [["timezone, 'PP')", "timezone, 'PP', { locale: cmDateLocale() })"]],
    append: DATE_LOCALE_IMPORT,
  },
  {
    suffix: '/dashboard/src/components/spree/order-issued-gift-cards-card.tsx',
    pieces: [
      [
        "format(parseISO(giftCard.expires_at), 'PP')",
        "format(parseISO(giftCard.expires_at), 'PP', { locale: cmDateLocale() })",
      ],
    ],
    append: DATE_LOCALE_IMPORT,
  },
  // The date picker's Russian locale also carries the accessible names of its buttons.
  {
    suffix: '/dashboard-ui/src/ui/calendar.tsx',
    pieces: [
      [
        'locale={locale ?? activeDateLocale()}',
        "locale={locale ?? (activeDateLocale().code === 'ru' ? cmDayPickerRu : activeDateLocale())}",
      ],
    ],
    append: "import { ru as cmDayPickerRu } from 'react-day-picker/locale/ru'",
  },

  // Status words, and only the first letter in upper case.
  {
    suffix: '/dashboard-ui/src/ui/badge.tsx',
    pieces: [
      [
        "whitespace-nowrap text-base capitalize',",
        "whitespace-nowrap text-base',\n        !cmStatusText(cmI18n.language, status, label) && 'capitalize',",
      ],
      [
        "{label ?? status.replace(/_/g, ' ')}",
        "{cmStatusText(cmI18n.language, status, label) ?? label ?? status.replace(/_/g, ' ')}",
      ],
    ],
    append: `${I18N_IMPORT}\nimport { statusText as cmStatusText } from ${statusWords}`,
  },
  {
    suffix: '/dashboard-core/src/tables/stock-locations.tsx',
    pieces: [
      [
        '<span className="capitalize">{label}</span>',
        "<span className={i18n.language === 'ru' ? undefined : 'capitalize'}>{cmStatusText(i18n.language, sl.kind, label) ?? label}</span>",
      ],
    ],
    append: `import { statusText as cmStatusText } from ${statusWords}`,
  },

  {
    suffix: '/dashboard/src/routes/_authenticated/$storeId/orders/index.tsx',
    pieces: [
      [
        '\n              New Order\n',
        "\n              {cmI18n.t('admin.pages.orders.new.title')}\n",
      ],
    ],
    append: I18N_IMPORT,
  },
  // The submit button says what it does; the page title keeps its own text.
  {
    suffix: '/dashboard/src/routes/_authenticated/$storeId/orders/new.tsx',
    pieces: [
      [
        ": t('admin.pages.orders.new.title')}",
        ": t('admin.pages.orders.new.submit', { defaultValue: t('admin.pages.orders.new.title') })}",
      ],
    ],
  },
  // Narrower tabs, so four Russian names fit the Rankings card without being cut off.
  {
    suffix: '/dashboard/src/routes/_authenticated/$storeId/index.tsx',
    pieces: [
      [
        '<TabsTrigger key={value} value={value} className="whitespace-nowrap">',
        '<TabsTrigger key={value} value={value} className="whitespace-nowrap px-1">',
      ],
    ],
  },
  // A customer has a name ("Имя"); the shared field label is also used for things ("Название").
  {
    suffix: '/dashboard/src/tables/customers.tsx',
    pieces: [
      [
        "label: i18n.t('admin.fields.name.label'),",
        "label: i18n.language === 'ru' ? 'Имя' : i18n.t('admin.fields.name.label'),",
      ],
    ],
  },
  // The editor waits for the store's language instead of starting in English, so a draft is never
  // saved under a guessed one.
  {
    suffix:
      '/dashboard/src/routes/_authenticated/$storeId/settings/emails/templates/$templateId.tsx',
    pieces: [
      ['const { defaultLocale } = useStore()', 'const { store, defaultLocale } = useStore()'],
      [
        'const [language, setLanguage] = useState<string>(defaultLocale)',
        "const [pickedLanguage, setLanguage] = useState<string>()\n  const language = pickedLanguage ?? (store ? defaultLocale : '')",
      ],
      [
        'useEmailTemplate(templateId, language, canRead)',
        "useEmailTemplate(templateId, language, canRead && language !== '')",
      ],
    ],
  },
]
