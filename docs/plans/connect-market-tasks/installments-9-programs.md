# ТЗ installments-9: программы и итог покупки, серверная часть
Статус: в работе. Имена полей в наших ответах с подчёркиванием, точный вид в `installments-5b-site-programs.md`
Исполнитель: haiku
Сначала прочитать `installments-0-contract.md` и описание API (разделы «Доступные программы», «Создать заказ», `summary`, «Что писать покупателю»).

## Зона ответственности (пути от `deploy/connect-market/server/`)
- `app/models/connect_market/installments/{client,http_client,gateway,programs,operation,request_builder}.rb`, `app/controllers/connect_market/store_installment_programs_controller.rb`, `app/controllers/connect_market/store_site_installments_controller.rb`, `app/models/connect_market/seller_sites/start_installment.rb`, `config/routes.rb` (одна строка);
- миграция `db/migrate/20261222150000_add_program_to_connect_installments.rb` (`operations.program` string null), `db/schema.rb`; `spec/support/fake_installments_client.rb` и спеки этих файлов.

## Шаги
1. `Client#programs(request)` → массив `{ program:, title:, subtitle:, example: }`; `Client#summary(operation_id)` → Hash или nil. Чтение 3 секунды; ошибка → `Unavailable`. Ответ проверять по описанию: `program` только `bnpl` или `murabaha`, суммы целые, даты ISO; лишние поля отбросить.
2. `Programs.call(purchase)`: `Availability` не пройдена, ошибка или нет ответа → `[]`. Кэш 60 секунд по отпечатку и подключению.
3. `GET /api/v3/store/connect/carts/:id/installment_programs` → `{ data: [...] }`. Доступ к корзине проверять так же, как соседние методы корзины Store API: чужая корзина 404.
4. Сайт продавца: `POST /api/v3/store/connect/installments/programs` с `items` → то же; строки проверяет `SiteLines`.
5. `create_payment_session`: `external_data[:program]`; допустима только программа из `Programs.call`; не передана → первая из списка; пусто → `GatewayError`. Смена программы при открытой операции: как смена корзины, сначала отмена. Записать `Operation.program`.
6. `summary` отдавать только при `completed`: сайту по токену покупки, маркетплейсу владельцу заказа. В `/installments/:token` добавить `continue_url` (`redirect_url` сессии), только пока операция `open` и срок не вышел.

## Тесты
Пустой список; таймаут; чужая корзина; программа не из списка; смена программы; `summary` чужому не отдаётся; `continue_url` исчезает после завершения; название партнёра не попадает в журнал.

## Готово, когда
Все спеки `spec/models/connect_market/installments`, `spec/requests/connect_market/*installment*` дают `0 failures`, без `skip` и `pending`. Миграция накатывается, откатывается на шаг и накатывается снова; `db/schema.rb` получен дампом, база из него создаётся с нуля. Имена индексов не длиннее 63 знаков. `git status --porcelain` только из зоны.

## Дополнение: наценка
- У `murabaha` в `example` и `summary` наценка больше 0, а `total_amount` больше суммы заказа. Это не расхождение: сумму операции сверять только с суммой заказа, `total_amount` и `markup` передавать покупателю как есть.
- Тест: заказ с `murabaha`, `summary.total_amount` больше суммы заказа, статус `completed` → заказ размещён на сумму без наценки, отметки `amount_mismatch` нет.
- Покупателю до перехода показывать цену, наценку и итог тремя строками. Список доступных программ в коде не закреплять: показывать то, что вернул `programs`.
- Примеры ответов лежат в `spec/fixtures/connect_installments/` (добавляет ТЗ 8). Разбор `programs` и `summary` проверять на них.

## Уточнения
- Известные виды программ: `bnpl` и `murabaha`. Незнакомый вид отбрасывать. Какие из известных доступны, решает только ответ `programs`: проверок «murabaha закрыта» и подстановки `bnpl` в коде нет.
- `422 program_not_available` при создании заказа → `GatewayError` с тем же текстом, что при пустом списке; операция закрыта, корзина и её товар свободны, повтор с другой программой работает. Тест обязателен.
- Способ оплаты в списке корзины (`Availability`) от `programs` не зависит: лишнего запроса на каждый показ корзины нет.
- `summary` и `programs` читаются через `HttpClient` по адресам из раздела «Методы» описания API. Название партнёра (`partnerTitle`) не писать в журнал, базу и ошибки.
- `hold.rb`, `spec/models/connect_market/installments/lifecycle/` и `spec/requests/connect_market/installments_journey_spec.rb` правит другой исполнитель. `FakeInstallmentsClient` только дополнять: прежние методы и ответы не менять, их использует он же.
