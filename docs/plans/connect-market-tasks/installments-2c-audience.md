# ТЗ installments-2c: кому видна рассрочка
Статус: в работе
Исполнитель: haiku
Сначала прочитать `installments-0-contract.md`.

## Цель
Рассрочка выключена, включена только тестовым покупателям или включена всем. По умолчанию выключена.

## Зона ответственности
- `deploy/connect-market/server/`: создать `app/models/connect_market/installments/audience.rb` и `spec/models/connect_market/installments/audience_spec.rb`; изменить `app/models/connect_market/installments/availability.rb`, `spec/models/connect_market/installments/availability_spec.rb`, `db/migrate/20261222130000_create_connect_installments.rb`, `db/schema.rb` (миграция ещё не выпущена, поэтому правим её, а не добавляем новую);
- `.github/workflows/connect-cloud-deploy.yml`: только переменные из шага 4.

## Шаги
1. Таблица `connect_installment_requests`: колонка `t.boolean :test_buyer, null: false, default: false`. То же в `schema.rb`.
2. `Audience`:
```ruby
class Audience
  MODES = %w[off test live].freeze
  class_attribute :mode            # значение CONNECT_INSTALLMENTS_MODE; пусто или незнакомое => 'off'
  class_attribute :test_customers  # CONNECT_INSTALLMENTS_TEST_CUSTOMERS: prefixed id покупателей через запятую => массив
  def self.open_to?(purchase) ; end
  def self.preview_code?(code) ; end   # сравнение с CONNECT_INSTALLMENTS_TEST_CODE
end
```
   `open_to?`: `live` → true; `off` → false; `test` → true, только если `purchase.customer&.prefixed_id` есть в `test_customers` или `purchase` это `Spree::Order`, для которого есть `SiteRequest` с `test_buyer: true`. `metadata` не читать: её может прислать покупатель.
   `preview_code?`: true только в режиме `test`, когда код в ENV не короче 20 знаков и совпал через `ActiveSupport::SecurityUtils.secure_compare`. Код читать из ENV при вызове, нигде не печатать.
3. `Availability`: сразу после `:not_configured` вернуть `:closed`, если `Audience.open_to?(purchase)` ложно. В спеке `availability_spec.rb` поставить `Audience.mode = 'live'` в `before` и вернуть прежнее значение в `after`; добавить случай `:closed`.
4. `connect-cloud-deploy.yml`: передать контейнеру Rails `CONNECT_INSTALLMENTS_MODE: ${{ vars.CONNECT_INSTALLMENTS_MODE || 'off' }}`, `CONNECT_INSTALLMENTS_TEST_CUSTOMERS: ${{ vars.CONNECT_INSTALLMENTS_TEST_CUSTOMERS }}`, `CONNECT_INSTALLMENTS_TEST_CODE: ${{ secrets.CONNECT_INSTALLMENTS_TEST_CODE }}` тем же способом, что соседние переменные. Проследи по файлу весь путь соседней необязательной переменной `CONNECT_BUYER_OAUTH_CLIENT_IDS` до контейнера и повтори каждое место, где она названа. Пустое значение не должно ронять выпуск.

## Тесты
`off`, пустое и незнакомое значение → закрыто всем; `live` → открыто; `test` → тестовый покупатель да, другой нет, гость нет, заказ с сайта с `test_buyer` да, без него нет, подставленная `metadata` не помогает; код: верный, неверный, пустой, короткий, верный в режиме `live` → false.

## Готово, когда
`ruby -c` каждого файла → `Syntax OK`; YAML workflow разбирается; `git status --porcelain` только из зоны.
