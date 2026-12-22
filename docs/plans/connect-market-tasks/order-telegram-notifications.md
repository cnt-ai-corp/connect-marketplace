# Уведомления о новых заказах в Telegram
Статус: принято
Исполнитель: haiku

## Цель
После оформления заказа привязанный чат Telegram получает одно сообщение; без токена бота всё молча выключено.

## Контекст
Пути от `deploy/connect-market/server/`, если не сказано иное. Образцы: подписчик `app/subscribers/connect_market/installments/dispatch_subscriber.rb`, регистрация `config/initializers/connect_market_installments_lifecycle.rb:7-11`, задание `app/jobs/connect_market/installments/sync_job.rb`, задача rake `lib/tasks/connect_market_installments_method.rake`, расписание `config/recurring.yml`.
`order.placed` публикуется после фиксации заказа, но может потеряться при падении и прийти повторно. `order.completed` — его дубль, не подписываться.
Bot API: `POST https://api.telegram.org/bot<токен>/<метод>`, тело JSON, ответ `{"ok":true,"result":…}` или `{"ok":false,"error_code":403,"description":"…","parameters":{"retry_after":5,"migrate_to_chat_id":-100…}}`. Вебхук несёт заголовок `X-Telegram-Bot-Api-Secret-Token`. Ссылка `t.me/<бот>?start=<код>` присылает в личный чат `/start <код>`, `?startgroup=<код>` присылает в группу `/start@<бот> <код>`.

## Зона ответственности
Создать:
- `db/migrate/20261222160000_create_connect_order_notices.rb`
- `app/models/connect_market/order_notices.rb` и папка `app/models/connect_market/order_notices/`
- `app/jobs/connect_market/order_notices/`, `app/subscribers/connect_market/order_notices/`
- `app/controllers/connect_market/telegram_webhooks_controller.rb`
- `config/initializers/connect_market_order_notices.rb`, `lib/tasks/connect_market_order_notices.rake`
- спеки `spec/models/connect_market/order_notices/`, `spec/requests/connect_market/telegram_webhooks_spec.rb`
Изменить: `config/routes.rb` (одна строка), `config/recurring.yml` (одна запись), `config/initializers/filter_parameter_logging.rb` (если нужно для шага 5), `db/schema.rb`, только если он уже хранится в git, и `.github/workflows/connect-cloud-deploy.yml` в корне (две правки из шага 9).

## Шаги
1. Миграция.
   - `connect_order_notice_chats`: `store_id` bigint null: false; `chat_id` string; `title` string; `link_code_digest` string, уникальный индекс; `link_expires_at`, `linked_at`, `revoked_at` datetime; timestamps.
   - `connect_order_notices`: `order_id` bigint null: false; `chat_id` bigint null: false (ссылка на строку чата); `sent_at` datetime; `failed_at` datetime; timestamps; уникальный индекс по `[order_id, chat_id]`.
   Все индексы назвать явно, имя короче 60 символов.
2. `ConnectMarket::OrderNotices` (модуль): `bot_token` = `ENV['CONNECT_TELEGRAM_BOT_TOKEN'].presence`; `enabled?`; `webhook_secret` = HMAC-SHA256 hex от строки `telegram-webhook` с ключом `Rails.application.secret_key_base`.
3. `OrderNotices::Chat` и `OrderNotices::Notice` (таблицы выше). `Chat.active`: `linked_at` есть, `revoked_at` нет. `Chat.issue_link!(store:)` создаёт строку с кодом `SecureRandom.urlsafe_base64(24)`, хранит только SHA256, срок 24 часа, возвращает сам код. `Chat.link!(code:, chat_id:, title:)` под блокировкой строки: код верен, не просрочен, не использован → заполнить `chat_id`, `title`, `linked_at` и обнулить `link_code_digest`; если этот чат уже активен для того же магазина, новую строку удалить и вернуть прежнюю; иначе nil.
4. `OrderNotices::TelegramClient`: `get_me`, `set_webhook(url:, secret_token:)` с `allowed_updates: ["message"]`, `send_message(chat_id:, text:)` с `link_preview_options: {is_disabled: true}`. Net::HTTP, `open_timeout` 5, `read_timeout` 10. Ошибки: `Unavailable` (сеть, таймаут, 5xx, 429), `Refused` (остальные 4xx; поля `code`, `migrate_to_chat_id`). Адрес запроса содержит токен: он не должен попасть ни в текст ошибки, ни в журнал, ни в `cause`.
5. `POST /api/v3/webhooks/connect/telegram` → `connect_market/telegram_webhooks#create`, строку поставить до `mount Spree::Core::Engine`. Без `enabled?` ответ 404. Сравнить заголовок с `webhook_secret` через `ActiveSupport::SecurityUtils.secure_compare`, иначе 401. Тело больше 64 КБ → 413. Из `message.text` достать код по `/\A\/start(?:@\w+)? ([\w-]{20,64})\z/`; не подошло → 200 и ничего. Подошло → `Chat.link!`; при успехе поставить `ConfirmLinkJob`. Ответ всегда 200 пустой, чтобы Telegram не повторял. Текст сообщений не писать в журнал.
6. `ConfirmLinkJob(chat_row_id)` шлёт «Готово: сюда будут приходить новые заказы Connect Market.»
7. `DeliverJob(order_id, chat_row_id)`: выйти, если выключено, чат неактивен, заказ не завершён или отменён. Найти или создать `Notice` (учесть `RecordNotUnique`), выйти при `sent_at` или `failed_at`. Под `with_lock` строки `Notice` отправить и записать `sent_at`: так два задания не отправят дважды. `Unavailable` → `retry_on` с `:polynomially_longer`, 5 попыток. `Refused` с `migrate_to_chat_id` → обновить `chat_id` и повторить один раз. Другой `Refused` → `failed_at`; при коде 403 ещё `revoked_at` у чата; `Rails.error.report`.
   Текст (без телефона, имени, адреса и состава):
   ```
   Новый заказ <number>
   Сумма: <order.display_total>
   Магазин: <order.seller&.name или order.store.name>
   https://<ENV SPREE_HOST>/dashboard/<store.prefixed_id>/orders/<order.prefixed_id>
   ```
   Сверить адрес с маршрутами в `packages/dashboard/src/routes/_authenticated/$storeId/orders/` и с тем, как сервер отдаёт панель на `/dashboard`.
8. `OrderSubscriber` на `order.placed`: найти заказ по prefixed id (образец выше) и поставить `DeliverJob` на каждый активный чат его магазина. Регистрация в `config/initializers/connect_market_order_notices.rb` в `after_initialize`. `CatchUpJob` раз в 5 минут (`config/recurring.yml`, ключ `catch_up_order_notices`): для каждого активного чата заказы магазина с `completed_at` между максимумом из `linked_at` и `24.hours.ago` и `2.minutes.ago`, без `Notice` с `sent_at` или `failed_at`, не больше 50 → `DeliverJob`.
9. Файл деплоя, шаг сервера: в `ENV_OPTIONAL` (строка 94) дописать `CONNECT_TELEGRAM_BOT_TOKEN`; рядом с `CONNECT_INSTALLMENTS_PLATFORM_SECRET` добавить `CONNECT_TELEGRAM_BOT_TOKEN: ${{ secrets.MARKET_TELEGRAM_BOT_TOKEN }}`.
10. Rake `connect_market:order_notices:link`: проверить `enabled?`, вызвать `get_me`, `set_webhook` на `https://<SPREE_HOST>/api/v3/webhooks/connect/telegram`, выдать код и напечатать две ссылки (личный чат и группа) и срок 24 часа. Токен бота не печатать.

## Тесты (WebMock, без настоящей сети)
1. Без токена: подписчик, `CatchUpJob` и вебхук (404) ничего не делают, `DeliverJob` не ходит в сеть.
2. Заказ оформлен → одно сообщение с номером, суммой, магазином и ссылкой; телефона, почты и имени покупателя в теле запроса нет.
3. `DeliverJob` дважды → один запрос.
4. 500, затем 200 → отправлено; 429 тоже повторяется.
5. 403 → `failed_at`, чат отозван, повторов нет.
6. `migrate_to_chat_id` → новый id сохранён, сообщение ушло.
7. `CatchUpJob` находит пропущенный заказ, не берёт заказ старше привязки, отменённый и уже отправленный.
8. Вебхук: неверный секрет 401; верный код привязывает личный чат и группу (`/start@bot код`); повтор кода, просроченный и чужой код не привязывают.
9. Заказ одного магазина не уходит в чат другого.
10. Ошибка сети не содержит токен ни в `message`, ни в `cause`.
11. Миграция: прогнать, откатить, прогнать снова (`db:migrate`, `db:rollback STEP=1`, `db:migrate`), вывод в отчёт.

## Готово, когда
- `/private/tmp/claude-501/s/940315908972/scratchpad/spec.sh <корень worktree> spec/models/connect_market/order_notices spec/requests/connect_market/telegram_webhooks_spec.rb` → 0 failures (таймаут 600000)
- `pnpm exec biome check .github/workflows/connect-cloud-deploy.yml` → без ошибок формата

## ✅ Делать
- [ ] Комментарии в коде на английском, только где неочевидно зачем: таков стиль проекта
- [ ] Каждый пункт раздела «Тесты» — отдельный тест: приёмка идёт по списку
- [ ] Форматтер только на своих файлах: иначе чужой diff

## ❌ Не делать
- [ ] Не менять файлы вне зоны, `spree/` и `packages/`: это чужой код, каждая правка мешает обновлениям
- [ ] Не коммитить, не пушить, не обращаться к проду и внешним сервисам: это делает оркестратор
- [ ] Не писать в код и тесты настоящие номера, имена, токены: репозиторий публичный
- [ ] Не показывать людям слово «Spree»: у продукта свой бренд
- [ ] Не ослаблять и не удалять существующие тесты, кроме прямо названных здесь
- [ ] Не запускать других агентов

## Стоп-условие
Шаг невыполним, нужен файл вне зоны, ТЗ противоречит коду или чужой тест падает не из-за вашей правки: остановиться и сообщить.

## Отчёт
Чеклист всех пунктов «Делать», «Не делать», «Тесты», «Готово, когда» с доказательством (файл:строка или итоговая строка команды). Затем `git status --porcelain`, отклонения, что не сделано. Полный вывод только у упавших команд.
