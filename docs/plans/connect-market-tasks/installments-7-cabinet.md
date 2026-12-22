# ТЗ installments-7: рассрочка в кабинете продавца
Статус: ждёт installments-2b
Исполнитель: haiku
Сначала прочитать `installments-0-contract.md`.

## Зона ответственности
- `deploy/connect-market/server/`: `app/controllers/connect_market/seller_installments_controller.rb`, `config/routes.rb` (две строки в `/api/v3/seller/connect`), `app/agent_tools/connect_market/seller_tools/get_site.rb`, `spec/requests/connect_market/seller_installments_spec.rb`;
- `packages/seller-dashboard-starter/src/connect-market/{installments-card.tsx,installments-client.ts,register.ts}`;
- `deploy/connect-market/dashboard-brand/locales/*.json` (раздел `connect_market.installments`);
- `deploy/connect-market/docs/installments.ru.md`, `deploy/connect-market/docs/README.ru.md`.

## Шаги
1. `GET /api/v3/seller/connect/installments` → `{ data: { status, enabled, available, connectable, categories: [{ name, code, allowed }] } }`. `connectable` = `Client.current` настроен. `available` = кабинет `usable?` и клиент настроен. `categories` — разделы сайта продавца. `merchant_id` не отдавать. `PATCH` принимает только `enabled`: boolean, иначе 422; включить можно только при `approved`, иначе 422 с текстом; `status` и `merchant_id` в теле игнорировать. Права `scoped_resource :seller_profile`, образец `seller_sites_controller.rb`. Записи нет → `status: none`, строку при GET не создавать.
2. Карточка «Рассрочка» в слоте `seller.team.after`, `position: 110`, образец `api-keys-card.tsx`: статус словами (не подключена, на рассмотрении, одобрена, приостановлена), переключатель «Принимать рассрочку», список разделов с отметкой. При `none` и `connectable: true` кнопка «Подключить магазин»: `POST /api/v3/seller/connect/installments/connection`, затем переход на `authorize_url` (только `https`). При `connectable: false`: «Рассрочка скоро появится». Параметр `?installments=connected|denied|failed` показать сообщением. При подключённом магазине кнопка «Отключить» с подтверждением: `DELETE` на тот же адрес. Сами эти адреса пишет ТЗ 8, их не создавать.
3. MCP: `get_site` добавляет поле `installments: { status, enabled }`. Новых инструментов и изменения через MCP нет.
4. Тексты для всех языков папки `locales`, русский и английский точно.
5. Инструкция продавцу из раздела «Инструкция для продавца» плана, плюс: контакт покупателя с сайта в примечании к заказу; частые вопросы; ссылка из `README.ru.md`.

## Тесты
Чтение без записи; включение до одобрения 422; после одобрения 200; `status` в теле не меняет статус; ключ без права записи 403; другой продавец не видит чужое; MCP отдаёт поле.

## Готово, когда
`ruby -c`; JSON локалей разбирается; типы пакета `seller-dashboard-starter` и Biome на изменённых файлах → exit 0; `git status --porcelain` только из зоны.
