# ТЗ: сбой сервера рассрочки отличается от «программ нет»
Статус: в работе
Исполнитель: haiku

## Цель
Если сервер рассрочки не ответил, API магазина отвечает 503, а не пустым списком программ. Сайты показывают «Повторить» вместо «недоступна».

## Пять правил (AGENTS.md, пункт 12)
Операции прежние, ссылок и QR нет, запись не выполняется. Слабая связь: 503 означает «спросить ещё раз». Инструмента MCP у списка программ нет: это выбор покупателя на оформлении.

## Контекст
- `Installments::Programs.call` и `.for_site` превращают любую `Client::Error` в `[]`.
- `Client::Unavailable`: исход неизвестен. `Client::Refused`: окончательный отказ, для него `[]` остаётся.
- Без настроенного сервера (`Client.current` пуст) рассрочка выключена: `[]` остаётся.

## Зона ответственности (от `deploy/connect-market/server/`)
- `app/models/connect_market/installments/programs.rb`
- `app/controllers/connect_market/store_installment_programs_controller.rb`
- `app/controllers/connect_market/store_site_installments_controller.rb`, только метод `programs`
- `spec/models/connect_market/installments/programs_spec.rb`
- `spec/requests/connect_market/store_installment_programs_spec.rb`
- `spec/requests/connect_market/site_installments_spec.rb`

## Шаги
1. `Programs.call` и `.for_site`: в начале `return [] if Client.current.nil?`. Ловить только `Client::Refused` (и `Spree::Core::GatewayError` в `call`, как сейчас). `Client::Unavailable` пропускать наружу. Поправить комментарии.
2. Оба контроллера: `rescue` для `Installments::Client::Unavailable` → `render_error` с кодом `ERROR_CODES[:gateway_error]`, текстом `I18n.t('connect_market.errors.site_installments.unavailable')` и статусом `:service_unavailable`. Образец: метод `create` в `store_site_installments_controller.rb`.

## Тесты
Первые два должны падать до правки, показать падение.
1. Сервер недоступен: оба адреса отвечают 503 с кодом `gateway_error`; следующий запрос после восстановления отвечает 200 со списком.
2. `Programs.call` и `.for_site` при недоступности бросают `Client::Unavailable`.
3. Отказ `Refused`: 200 и пустой список.
4. Сервер не настроен: 200 и пустой список.

## Не делать
- [ ] Не менять `Programs.list`, `Gateway`, `Availability`.
- [ ] Не коммитить и не пушить.

## Стоп-условие
Нужен файл вне зоны или падает чужой тест: остановись и сообщи.

## Готово, когда
- Все проверки `spec/models/connect_market/installments` и `spec/requests/connect_market/*installment*` проходят.
- `git status --porcelain` показывает только файлы зоны.

## Отчёт
Чеклист с доказательствами: команда, итоговая строка, падение до правки. Отклонения. Что не сделано.
