# Russian terms and tone

The reader is a shop owner, a warehouse worker, a seller or a buyer, not a programmer. Use the same word everywhere.

## Tone

- Plain, short, polite. Address the reader as «вы» (lower case), or leave the pronoun out.
- Buttons are infinitives: «Сохранить», «Добавить товар», «Удалить». Page titles and column names are nouns: «Заказы», «Дата создания».
- Sentence case: only the first word is capitalised. Not «Способы Доставки», but «Способы доставки».
- Quotes are «ёлочки», the dash is « — ». Write «ё».
- Keep the meaning, not the word order. Do not translate word for word and do not add information.
- Short labels stay short: a column or button has little room. Keep a final full stop only where English has one. Keep `…`.
- Error fragments that follow a field name (Rails `errors.*`, for example "can't be blank") start with a lower-case letter: «не может быть пустым».

## Never change

- Placeholders: `{{count}}`, `{{name}}`, `%{name}`, `{name}`. Every one must be in the translation, spelled the same.
- Tags: `<strong>…</strong>`, `<0>…</0>`, `<br/>`. Nesting `$t(...)`.
- Code, URLs, header names (`X-Spree-Api-Key`), key prefixes (`sk_`, `pk_`), file names, CSV column names, currency and country codes.
- Product names: Connect Market, Connect ID, Stripe, Adyen, PayPal, Avalara, EasyPost, Meilisearch, Klaviyo, API, SDK, MCP. Webhook is «вебхук». SKU is «артикул (SKU)» in descriptions and «Артикул» in labels.

## Brand

Never write Spree, "open source" or spreecommerce.org. Write «Connect Market» where English names the product.

## Plurals

Keys end in `_one`, `_few`, `_many`, `_other` (Rails: `one`, `few`, `many`, `other`).

| Form | Numbers | Example |
| --- | --- | --- |
| one | 1, 21, 101 | {{count}} товар |
| few | 2–4, 22 | {{count}} товара |
| many | 0, 5–20, 25 | {{count}} товаров |
| other | 1.5 | {{count}} товара |

`one` is also used for 21. If English `one` has no number but the other forms do, you may add the number placeholder to Russian `one`. Agree verbs and adjectives: «Удалён {{count}} товар / Удалено {{count}} товара / Удалено {{count}} товаров».

## Terms

| English | Russian |
| --- | --- |
| Admin, dashboard, back office | Панель управления |
| Seller panel | Кабинет продавца |
| Staff | Сотрудники |
| Marketplace / Store / Storefront | Маркетплейс / Магазин / Витрина |
| Seller, vendor | Продавец |
| Customer | Покупатель |
| Customer group | Группа покупателей |
| Company (B2B) | Компания |
| Business entity | Юридическое лицо |
| Order / Draft order / Subscription | Заказ / Черновик заказа / Подписка |
| Order number | Номер заказа |
| Cart / Abandoned cart | Корзина / Брошенная корзина |
| Checkout | Оформление заказа |
| Line item | Позиция |
| Product / Product type | Товар / Тип товара |
| Variant | Вариант |
| Option type / Option value | Опция / Значение опции |
| Category / Collection | Категория / Подборка |
| Catalog / Price list | Каталог / Прайс-лист |
| Compare-at price | Цена до скидки |
| Cost price | Себестоимость |
| Net / Gross sales | Чистые / Валовые продажи |
| Margin | Маржа |
| Digital asset | Цифровой файл |
| Tag / Custom field / Metadata | Тег / Дополнительное поле / Метаданные |
| Media | Медиафайлы |
| Stock, inventory | Остатки |
| On hand / Available / Reserved / Committed | На складе / Доступно / В резерве / Зарезервировано под заказы |
| In stock / Out of stock | В наличии / Нет в наличии |
| Backorder / Backorderable | Предзаказ / Доступен для предзаказа |
| Stock location, warehouse | Склад |
| Stock transfer / Stock movement | Перемещение товара / Движение остатков |
| Purchase order (to a supplier) | Заказ поставщику |
| Purchase order number (B2B buyer's) | Номер заказа на закупку |
| Supplier | Поставщик |
| Fulfillment, shipment | Отправление |
| Fulfilled / Unfulfilled / Partially fulfilled | Отправлен / Не отправлен / Отправлен частично |
| Delivery, shipping | Доставка |
| Delivery method / zone / profile / rate | Способ / Зона / Профиль / Тариф доставки |
| Pickup / Pickup point | Самовывоз / Пункт выдачи |
| Shipping label / Packing slip | Этикетка / Упаковочный лист |
| Package type / Tracking number | Тип упаковки / Трек-номер |
| Carrier | Служба доставки |
| Payment / Payment method | Платёж / Способ оплаты |
| Authorize / Capture / Void (payment) | Авторизовать / Списать / Отменить авторизацию |
| Paid / Unpaid / Pending / Failed | Оплачен / Не оплачен / Ожидает / Ошибка |
| Refund / Return / Claim / Exchange | Возврат денег / Возврат товара / Претензия / Обмен |
| Store credit / Gift card | Баланс магазина / Подарочная карта |
| Invoice / Receipt / Credit note | Счёт / Чек / Корректировочный счёт |
| Promotion / Coupon code / Discount | Акция / Промокод / Скидка |
| Tax / Tax rate / Tax category / Tax exemption | Налог / Налоговая ставка / Налоговая категория / Освобождение от налога |
| Payout / Commission / Earnings | Выплата / Комиссия / Доход |
| Market / Channel | Рынок / Канал продаж |
| Locale | Язык |
| Draft / Active / Archived / Published | Черновик / Активен / В архиве / Опубликован |
| Approve / Reject / Suspend | Одобрить / Отклонить / Приостановить |
| Role / Permission / Scope | Роль / Право / Право доступа |
| API key (secret, publishable) | API-ключ (секретный, публичный) |
| Connected app | Подключённое приложение |
| Integration / Plugin / Provider | Интеграция / Плагин / Провайдер |
| Event / Subscriber | Событие / Подписчик |
| Import / Export / Report | Импорт / Экспорт / Отчёт |
| Settings, preferences | Настройки |
| Policy (legal) | Правила |
| Terms of Service / Privacy Policy | Условия использования / Политика конфиденциальности |
| Sign in / Sign out / Sign up | Войти / Выйти / Зарегистрироваться |
| Invitation | Приглашение |
| Slug | Адрес страницы |
| Search engine listing | Вид в поиске |
| Dismiss / Discard / Clear / Reset | Закрыть / Отменить изменения / Очистить / Сбросить |
| Save changes / Apply / Edit / Duplicate | Сохранить изменения / Применить / Изменить / Создать копию |
| Optional / Required | Необязательно / Обязательно |
