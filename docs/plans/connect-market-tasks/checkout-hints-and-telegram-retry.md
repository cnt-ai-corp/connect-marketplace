# ТЗ: подсказки оформления и повтор уведомлений
Статус: в работе
Исполнители: два haiku, части независимы и лежат в разных репозиториях

## Часть A. Витрина (репозиторий connect-market-storefront)

### Цель
Покупатель без почты видит, что телефон обязателен, а при отсутствии доставки видит настоящую причину.

### Зона ответственности
`src/components/checkout/AddressFormFields.tsx`, `src/components/checkout/AddressSection.tsx`, `src/components/checkout/DeliveryMethodSection.tsx`, `src/components/checkout/Summary.tsx`, `src/app/[country]/[locale]/(checkout)/checkout/[id]/CheckoutPageContent.tsx` (только пропсы `DeliveryMethodSection`), `messages/*.json`, тесты `src/components/checkout/__tests__/AddressSection.test.tsx` и новый `src/components/checkout/__tests__/DeliveryMethodSection.test.tsx`. Нужен другой файл → стоп.

### Шаги
1. `AddressFormFields.tsx`: новый необязательный проп `phoneRequired?: boolean`, по умолчанию `false`. Когда `true`, у поля телефона `placeholder` и `aria-label` равны `t("phoneRequired")` и есть `aria-required="true"`. Атрибут `required` не ставить: форма сохраняется сама при уходе с поля, а отказ показывает сервер.
2. `AddressSection.tsx`: в `<AddressFormFields idPrefix="ship" …>` передать `phoneRequired={!email.trim() || isSyntheticEmail(email)}`. Переменная `email` и `isSyntheticEmail` в файле уже есть.
3. `DeliveryMethodSection.tsx`: новый проп `hasAddress: boolean`. При пустом `fulfillments`: `hasAddress` ложно → прежний текст; истинно → `t("noDeliveryMethods")`.
4. `CheckoutPageContent.tsx`: передать `hasAddress={!!cart.shipping_address}`.
5. `Summary.tsx`: в строке доставки без `hasShipping`: есть `cart.shipping_address` → `t("deliveryUnavailable")`, нет → прежний текст.
6. `messages/*.json`, все шесть языков. `address.phoneRequired`: ru «Телефон», en «Phone», de «Telefon», es «Teléfono», fr «Téléphone», pl «Telefon». `checkout.noDeliveryMethods`: ru «Для этого адреса пока нет способов доставки.», en «There are no delivery methods for this address yet.»; de, es, fr, pl — точный перевод. `checkout.deliveryUnavailable`: ru «Недоступна», en «Unavailable»; остальные — точный перевод.

### Тесты
1. Гость с пустой почтой: у телефона подпись «Phone» и `aria-required`. После ввода почты подпись снова «Phone (optional)».
2. Вошедший со служебной почтой: телефон обязателен. С обычной почтой: нет.
3. `DeliveryMethodSection`: без адреса прежний текст, с адресом и пустым списком новый.

### Готово, когда
`tsc --noEmit`, `biome check .`, `tsx scripts/check-locale-parity.ts` и `vitest run src/components/checkout` завершаются с кодом 0.

## Часть B. Сервер (этот репозиторий)

### Цель
Неверный токен бота не теряет уведомление о заказе навсегда.

### Зона ответственности
В `deploy/connect-market/server/`: `app/models/connect_market/order_notices/telegram_client.rb`, `app/jobs/connect_market/order_notices/deliver_job.rb`, `app/jobs/connect_market/order_notices/confirm_link_job.rb`, `spec/models/connect_market/order_notices/telegram_client_spec.rb`, `spec/models/connect_market/order_notices/deliver_job_spec.rb`. Нужен другой файл → стоп.

### Шаги
1. `telegram_client.rb`: новый класс `class Misconfigured < StandardError; end` рядом с `Unavailable`. В `call`: код 401 или 404 → `raise Misconfigured, 'Telegram does not accept the bot token'`. Проверка стоит до проверки `Refused`. Так Telegram отвечает на неверный токен; чужой чат даёт 400 или 403 и остаётся `Refused`.
2. `deliver_job.rb` и `confirm_link_job.rb`: `discard_on(TelegramClient::Misconfigured) { |_job, error| Rails.error.report(error, handled: true) }`. У уведомления `sent_at` и `failed_at` остаются пустыми, поэтому его снова возьмёт `CatchUpJob`.
3. `confirm_link_job.rb`: `discard_on(TelegramClient::Refused)` с таким же блоком.

### Тесты
1. Клиент: 401 и 404 → `Misconfigured`; 400 и 403 → `Refused`. Токена нет ни в `message`, ни в `cause`.
2. `DeliverJob` при 401: ошибка не выходит наружу, `sent_at` и `failed_at` пусты, чат не отозван. Затем `CatchUpJob` ставит этот заказ в очередь снова, а успешный ответ проставляет `sent_at`.
3. `ConfirmLinkJob` при 403 и при 401 не падает.

### Готово, когда
Спеки `spec/models/connect_market/order_notices` и `spec/requests/connect_market/telegram_webhooks_spec.rb` зелёные.

## ✅ Делать (обе части)
- [ ] Комментарии в коде по-английски и только там, где неочевидно.
- [ ] Каждый случай из «Тесты» покрыть тестом: приёмка идёт по ним.
- [ ] Форматировать только свои файлы: чужой diff мешает слиянию.

## ❌ Не делать (обе части)
- [ ] Не менять файлы вне зоны: рядом работают другие.
- [ ] Не коммитить, не пушить, не обращаться к проду и внешним сервисам: выпуском занимается оркестратор.
- [ ] Не писать в код и тесты настоящие номера, имена и токены: репозитории открыты.
- [ ] Не ослаблять существующие тесты.

## Стоп-условие
Шаг невыполним, нужен файл вне зоны или ТЗ расходится с кодом → остановиться и сообщить.

## Отчёт
Чеклист по «Делать», «Не делать» и «Готово, когда» с доказательствами: команда и итоговая строка. Полный вывод только у упавших. Список файлов и отклонения.
