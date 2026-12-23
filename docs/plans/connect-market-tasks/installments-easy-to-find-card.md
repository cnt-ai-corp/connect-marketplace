# ТЗ: карточку «Рассрочка» легко найти в кабинете продавца
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Продавец находит карточку «Рассрочка» по пункту меню, по поиску в настройках и видит её первой под списком команды.

## Контекст
- Карточка стоит на странице `/settings/team`. Пункт меню называется «Команда», под списком первой идёт карточка ожидающих взносов, затем ключи API и только потом «Рассрочка»: `packages/seller-dashboard-starter/src/connect-market/register.ts`.
- Свои страницы панель продавца пока не поддерживает. Пункт меню меняется через реестр: `settingsNav.update(key, patch)`, `packages/dashboard-core/src/lib/settings-nav-registry.ts:139`. Ключ пункта `settings.team`, его слова для поиска `['users', 'staff', 'invite', 'members']`: `packages/seller-dashboard/src/nav/settings.ts:95`.
- `labelKey` важнее `label`, `descriptionKey` важнее `description`.

## Пять пунктов правила 12
- Действие прежнее: подключение магазина, новых экранов и методов нет. MCP не меняется.
- Ссылка прежняя: `/sellers/<id>/settings/team`.
- Связь: меняются только надписи и порядок карточек, запросов к серверу не прибавилось.
- Повтор безопасен: записи нет.
- QR и секретов нет.

## Зона ответственности
Можно менять: `packages/seller-dashboard-starter/src/connect-market/register.ts`, `deploy/connect-market/dashboard-brand/locales/{ar,de,en,es,fr,ja,pl,ru,vi,zh-CN}.json`, `deploy/connect-market/docs/installments.ru.md`.
Всё остальное только читать.

## Шаги
1. `register.ts`: в импорт из `@spree/seller-dashboard` добавь `settingsNav`. После импортов добавь:
   ```ts
   // The panel has no separate page for instalments yet, so the menu entry of the page that holds the card names it.
   settingsNav.update('settings.team', {
     labelKey: 'connect_market.installments.nav_label',
     descriptionKey: 'connect_market.installments.nav_description',
     keywords: ['users', 'staff', 'invite', 'members', 'installments', 'рассрочка', 'api'],
   })
   ```
2. `register.ts`: у `connect-market-installments` поставь `position: 80`. Другие позиции не меняй.
3. Во всех десяти файлах в объект `connect_market.installments` добавь два ключа, `nav_label` и `nav_description`:
   - ru: «Команда и рассрочка» / «Сотрудники, подключение рассрочки и ключи API»
   - en: "Team and installments" / "Team members, installments and API keys"
   - de: "Team und Ratenzahlung" / "Teammitglieder, Ratenzahlung und API-Schlüssel"
   - es: "Equipo y pago a plazos" / "Miembros del equipo, pago a plazos y claves API"
   - fr: "Équipe et paiement échelonné" / "Membres de l’équipe, paiement échelonné et clés API"
   - pl: "Zespół i raty" / "Członkowie zespołu, raty i klucze API"
   - ja: "チームと分割払い" / "チームメンバー、分割払い、APIキー"
   - vi: "Nhóm và trả góp" / "Thành viên nhóm, trả góp và khóa API"
   - zh-CN: "团队与分期付款" / "团队成员、分期付款和 API 密钥"
   - ar: "الفريق والتقسيط" / "أعضاء الفريق والتقسيط ومفاتيح API"
4. `installments.ru.md`, раздел «Как включить рассрочку», пункт 1 замени на: «1. Откройте кабинет продавца, затем «Настройки» и пункт «Команда и рассрочка». Карточка «Рассрочка» стоит сразу под списком команды.»

## ✅ Делать
- [ ] Сохранить отступы и порядок остальных ключей в JSON — иначе лишний diff.
- [ ] Комментарии в коде на английском — правило проекта.

## ❌ Не делать
- [ ] Не менять `packages/seller-dashboard/`, `packages/dashboard-core/` и `packages/dashboard-ui/` — это код upstream.
- [ ] Не коммитить, не пушить, не ставить пакеты, не запускать `npx` — это решает оркестратор.
- [ ] Не менять другие тексты — их нет в шагах.

## Стоп-условие
Шаг невыполним, файл вне зоны, ТЗ противоречит коду или проверка падает не по твоей правке — остановись и сообщи.

## Готово, когда
Из `packages/seller-dashboard-starter`:
- `node_modules/.bin/tsc --noEmit -p .` → exit 0
- `node_modules/.bin/vitest run src/connect-market` → все тесты прошли
Из корня: `node_modules/.bin/biome check packages/seller-dashboard-starter/src/connect-market` → exit 0; `node --test deploy/connect-market/dashboard-brand/vite-plugin.test.mjs` → 0 fail; `git status --porcelain` показывает только файлы зоны.

## Отчёт
Чеклист по разделам «Делать», «Не делать» и «Готово, когда» с доказательством, изменённые файлы, отклонения, что не сделано.
