# ТЗ: временный адрес сайта продавца
Статус: в работе
Исполнитель: haiku

## Цель
Пока у основного домена сайта нет DNS, покупатель после договора возвращается на временный адрес. При подключении рассрочки передаются оба адреса, поэтому после переезда подключать магазин заново не нужно.

## Контекст
- Все пути от `deploy/connect-market/server/`.
- `SellerSite.domain` — основной домен, `SellerSite#url` — `"https://#{domain}"`.
- `gateway.rb`, `return_url_for`: `"https://#{site_request.seller_site.domain}/installment/result"`.
- `connect_shop.rb`, `return_urls(seller, storefront)`: адрес витрины и `"#{site.url}/installment/result"`. Рассрочка принимает только адреса, переданные при подключении.

## Зона ответственности
`app/models/connect_market/seller_site.rb`, `app/models/connect_market/installments/gateway.rb` (только `return_url_for`), `app/models/connect_market/installments/connect_shop.rb` (только `return_urls`), новый `db/migrate/20261223110000_add_temporary_domain_to_connect_seller_sites.rb`, `spec/models/connect_market/installments/connect_shop_spec.rb`, `spec/models/connect_market/installments/gateway_spec.rb` (только новые примеры), новый `spec/models/connect_market/seller_site_temporary_domain_spec.rb`.

## Шаги
1. Миграция `AddTemporaryDomainToConnectSellerSites < ActiveRecord::Migration[8.1]`: в `connect_seller_sites` колонка `temporary_domain` (string, null) и уникальный индекс по ней.
2. `seller_site.rb`:
   - проверка `temporary_domain`: пусто или формат `/\A[a-z0-9-]+(\.[a-z0-9-]+)+\z/`, уникальность с `allow_nil: true`; пустая строка сохраняется как `nil` (`normalizes`);
   - `def url` → `"https://#{temporary_domain || domain}"`, над ним комментарий на английском: сайт открыт на временном адресе, пока основной домен не указывает на него;
   - `def urls` → `[temporary_domain, domain].compact.uniq.map { |host| "https://#{host}" }`.
3. `gateway.rb`, `return_url_for`: `"#{site_request.seller_site.url}/installment/result"`.
4. `connect_shop.rb`, `return_urls`: вместо одного адреса сайта добавь `site.urls.map { |url| "#{url}/installment/result" }`.

## Тесты — написать
1. Без временного адреса `url`, `urls`, адрес возврата и `returnUrls` прежние.
2. С временным: `url` временный, `urls` — временный, затем основной.
3. Подключение с временным адресом: в `returnUrls` три адреса: витрина, временный, основной.
4. Договор с сайта: `return_url` на временном адресе; временный убран → на основном.
5. Неверный формат (`https://a.b`, `a b.ru`, `a`) отклонён; пустая строка → `nil`; повтор у другого сайта отклонён.

## ✅ Делать
- [ ] `spec.sh <корень твоего worktree> spec/models/connect_market/seller_site_temporary_domain_spec.rb spec/models/connect_market/installments/connect_shop_spec.rb spec/models/connect_market/installments/gateway_spec.rb spec/requests/connect_market/seller_sites_spec.rb spec/requests/connect_market/site_installments_spec.rb` → 0 failures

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
