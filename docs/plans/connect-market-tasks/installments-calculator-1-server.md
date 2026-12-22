# ТЗ: калькулятор рассрочки, часть 1. Сервер
Статус: в работе
Исполнитель: haiku. Начинать после приёмки `installments-down-payment-1-server.md`: общие файлы.

## Цель
По строкам «вариант товара и количество» сервер отдаёт варианты рассрочки для показа: взнос, число платежей, сумма платежа.

## Контекст
- Все пути от `deploy/connect-market/server/`.
- Рассрочка: `POST /v1/merchant/calculator`, ключ подключения, тело `{"currency":"RUB","price":10000000,"category":"electronics"}`. Ответ: `validUntil` и `options[]`. В варианте `program`, `title` и либо `selected` (`installments`, `interval`, `downPayment`, `regularPayment`, `markup`, `totalAmount`), либо `unavailableReason`. Незнакомые поля пропускаем. 401 — ключ отозван.
- Покупатель пока рассрочку не видит. Калькулятор открывается теми же условиями, что и покупка: `StartInstallment.open_for_site?` для сайта продавца, `Audience.current_mode == 'live'` для маркетплейса.
- Образцы: `programs` в `http_client.rb`, `Programs.for_site` и `site_item` в `programs.rb`, действие `programs` в `store_site_installments_controller.rb`.

## Зона ответственности
`app/models/connect_market/installments/{client,http_client}.rb`, новый `app/models/connect_market/installments/calculator.rb`, новый `app/controllers/connect_market/store_installment_calculators_controller.rb`, `config/routes.rb`, `spec/support/fake_installments_client.rb`, новые `spec/models/connect_market/installments/calculator_spec.rb`, `spec/requests/connect_market/store_installment_calculators_spec.rb`, и `spec/models/connect_market/installments/http_client_spec.rb` (только новые примеры).

## Шаги
1. `client.rb`: метод `calculator(request)` с `raise NotImplementedError` и комментарием `# => { valid_until: Time, options: Array }`.
2. `http_client.rb`: `calculator(request)` по образцу `programs`: то же подключение по `merchant_id`, `gateway_call(:post, '/v1/merchant/calculator', …, read_timeout: QUICK_READ_TIMEOUT, body: { currency:, price:, category: })`. Разбор: `valid_until: Time.iso8601(data.fetch('validUntil'))`, `options` не массив → `Client::Unavailable`. Вариант без `selected`, с программой не из `Client::PROGRAMS` или с неверным полем пропусти, остальные оставь. Поля варианта: `program`, `title`, `down_payment`, `installments`, `interval` (`week`, `two_weeks`, `month`; другое значение → `nil`), `regular_payment`, `markup`, `total_amount`. Деньги и `installments` через `whole`; `installments` меньше 1 → вариант пропустить.
3. `calculator.rb`, `ConnectMarket::Installments::Calculator.call(account:, lines:)`, `lines` — массив `{ variant_id:, quantity: }` с целым количеством:
   - `Client.current` нет, счёт не `usable?`, строк нет → `EMPTY` = `{ valid_until: nil, options: [] }`;
   - цена каждой строки `variant.amount_in('RUB')` с сервера; нет варианта, цены или кода категории (`CategoryCode.for_product`), в сумме есть доля копейки → `EMPTY`;
   - у строк разные коды категорий → `EMPTY`: рассрочка считает одну категорию за раз;
   - кэш `Rails.cache`, ключ `connect_market:installments:calculator:` и SHA256 от `merchant_id`, валюты, цены и категории. Хранить до `valid_until` из ответа. `valid_until` уже прошёл → не хранить. Своего срока нет;
   - `Client::Refused` → `EMPTY`; `Client::Unavailable` пробросить.
4. Контроллер `StoreInstallmentCalculatorsController < Spree::Api::V3::Store::BaseController`, действие `create`, `Cache-Control: no-store`, ограничение 120 запросов в минуту, как у `programs`:
   - `items` не массив, пустой или длиннее 50 → 422; строка без текстового `variant_id` или с количеством вне 1..99 → 422;
   - ключ запроса относится к сайту продавца (`SellerSite.for_channel(current_api_key.channel)`): не `StartInstallment.open_for_site?(site:, preview_code:)` → `EMPTY`; строки берёт `SellerSites::SiteLines.call(site:, items:)`, как `StartInstallment.programs`; счёт `Account.find_by(seller: site.seller)`;
   - иначе маркетплейс: `Audience.current_mode` не `'live'` → `EMPTY`; варианты ищи среди товаров текущего магазина; продавец у всех товаров один и тот же и не пустой, иначе `EMPTY`; счёт этого продавца с `test_connection_for_live_audience?` → `EMPTY`;
   - ответ `{ data: { valid_until: iso8601 или null, options: [...] } }`;
   - `Client::Unavailable` → 503, как в `programs`.
5. `routes.rb`: рядом с `installments/programs` добавь `post 'installments/calculator', to: 'store_installment_calculators#create'`.
6. `fake_installments_client.rb`: `attr_accessor :calculator_result`, `attr_reader :calculator_calls`, метод `calculator(request)` по образцу `programs`. По умолчанию `{ valid_until: 5.minutes.from_now, options: [] }`.

## Поправка (важнее шагов)
- Первая проверка до всех остальных, и для сайта, и для маркетплейса: нет активного способа оплаты (`Spree::PaymentMethod.active.where(type: ConnectShop::GATEWAY_TYPE)` пуст) → `EMPTY`. Витрина сама доступность не проверяет, поэтому скрывает рассрочку только сервер. Исключение одно: сайт с верным кодом предпросмотра.

## Тесты — написать
1. HTTP: верный ответ разобран; вариант с `unavailableReason` пропущен; дробная сумма портит только свой вариант; нет `options` → `Unavailable`; 401 → `Refused`.
2. Цена из запроса браузера не используется: лишнее поле `price` в строке ни на что не влияет.
3. Количество 2 → в рассрочку ушла двойная цена.
4. Повтор до `valid_until` → один вызов; после → второй; другая цена → второй.
5. Разные категории, товар без кода, нет счёта, режим закрыт → `options: []` и ни одного вызова рассрочки.
6. Сайт в режиме `test`: без кода предпросмотра `[]`, с кодом варианты есть.
7. Маркетплейс: товары двух продавцов → `[]`; тестовое подключение при `live` → `[]`.
8. Способ оплаты неактивен: маркетплейс при режиме `live` → `[]` и ни одного вызова рассрочки; сайт без кода предпросмотра → `[]`.
9. Рассрочка недоступна → 503. Неверные строки → 422.

## ✅ Делать
- [ ] `spec.sh <корень твоего worktree> spec/models/connect_market/installments spec/requests/connect_market/store_installment_calculators_spec.rb spec/requests/connect_market/site_installments_spec.rb spec/requests/connect_market/store_installment_programs_spec.rb` → 0 failures
- [ ] комментарии в коде на английском, только к неочевидному

## ❌ Не делать
- [ ] не менять файлы вне зоны: их правят параллельные исполнители
- [ ] не коммитить, не пушить, не ставить пакеты, не обращаться к рабочим серверам: это решает оркестратор
- [ ] не улучшать и не переписывать то, чего нет в шагах: лишнее не пройдёт приёмку
- [ ] не считать взнос, платёж или срок самому и не брать цену из браузера: суммы приходят только с сервера рассрочки
- [ ] не писать слова «кредит» и «проценты», названия партнёров и настоящие условия: репозиторий открыт, в тестах только вымышленные суммы
- [ ] не запускать `npx biome`: он качает чужую версию

## Стоп-условие
Шаг противоречит коду, нужен файл вне зоны или тест падает не из-за твоей правки: остановись и сообщи.

## Готово, когда
- все команды из «Делать» → exit 0
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист всех пунктов «Тесты», «Делать», «Не делать» и «Готово, когда» с доказательствами (команда и итоговая строка), изменённые файлы, отклонения, что не сделано. Сжато.
