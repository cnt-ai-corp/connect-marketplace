# Покупатель без почты: сервер
Статус: принято
Исполнитель: haiku

## Цель
Письма не уходят на служебные адреса Connect ID, такой адрес не открывает чужой аккаунт, а заказ без почты принимается только с телефоном.

## Контекст
Все пути от `deploy/connect-market/server/`. У человека без почты Connect ID присылает `email` вида `<цифры>@cnt.me` и `email_verified: true` (раньше `<цифры>@phone.id.cnt.me`). Цифры — номер телефона, а номер может перейти другому человеку. Адреса с буквами на `cnt.me` — настоящие ящики.
Список служебных доменов: `app/models/connect_id/synthetic_email.rb:8`. Вход: `app/models/connect_id/code_exchange_strategy.rb`, регистрация `config/initializers/connect_id.rb`. Базовый класс (только читать): `spree/core/app/models/spree/authentication/strategies/oidc_strategy.rb`, методы `resolve_user`, `find_linkable_user`, класс `Factory`.

## Зона ответственности
Можно менять и создавать:
- `app/models/connect_id/synthetic_email.rb`, `app/models/connect_id/code_exchange_strategy.rb`
- новые `app/models/connect_id/phone_address_linking.rb`, `app/models/connect_id/staff_strategy.rb`
- `config/initializers/connect_id.rb`, новый `config/initializers/connect_market_checkout_contact.rb`
- `config/locales/connect_market.ru.yml` и `connect_market.en.yml`, если такие файлы есть; иначе те файлы `config/locales/`, где уже лежат ключи `connect_market.errors`
- спеки: `spec/models/connect_id/*`, `spec/requests/connect_id/*`, новый `spec/requests/connect_market/checkout_contact_spec.rb`

## Шаги
1. `SyntheticEmail.synthetic?(address)` возвращает true для доменов из `DOMAINS` и для адреса, который после `strip.downcase` подходит под `/\A\d{7,15}@cnt\.me\z/`. `ada@cnt.me` и `123@cnt.me` — false.
2. Добавить `SyntheticEmail.phone_address?(address)`: true только для `/\A\d{7,15}@(?:phone\.id\.)?cnt\.me\z/` (после `strip.downcase`).
3. `TEST_ACCOUNT` должен узнавать `7999000010<цифра>` и на `@phone.id.cnt.me`, и на `@cnt.me`.
4. Модуль `ConnectId::PhoneAddressLinking` с приватным методом `find_linkable_user(claims)`: вызвать `super`; если пользователь найден, `SyntheticEmail.phone_address?(claims['email'])` истинно и у пользователя уже есть запись `identities` с `provider: registry_key`, вернуть nil. Иначе вернуть найденного. Включить через `prepend` в `CodeExchangeStrategy`.
5. `ConnectId::StaffStrategy < Spree::Authentication::Strategies::OidcStrategy` с тем же `prepend` и своей `Factory < Spree::Authentication::Strategies::OidcStrategy::Factory`: переопределить `build`, чтобы создавался `StaffStrategy`, и `self.configure`, чтобы возвращалась эта фабрика (образец: `code_exchange_strategy.rb:13-41`). В `config/initializers/connect_id.rb` для `admin_authentication_strategies` взять её. Остальные параметры не менять.
6. `provision_user`: если `SyntheticEmail.phone_address?(claims['email'])`, адрес аккаунта — `SyntheticEmail.for(claims['sub'])`. Признак тестовой учётки в `metadata` считать по адресу из claims, а если его нет — по адресу аккаунта.
7. `config/initializers/connect_market_checkout_contact.rb`: в `Rails.application.config.after_initialize` вызвать `Spree::Checkout::Registry.add_requirement` дважды, шаг `address`. Сигнатура: `spree/core/lib/spree/checkout/registry.rb:51`. Прочитать `requirement.rb` рядом, чтобы понять `applicable`.
   - `field: 'phone'`: применяется к `Spree::Cart` с `SyntheticEmail.synthetic?(cart.email)` и заполненным `ship_address`; выполнено, если `cart.ship_address.phone` не пуст.
   - `field: 'email'`: применяется к `Spree::Cart` со служебной почтой, где есть цифровой товар (найти в `spree/core/app/models` готовый метод «digital» у позиции или варианта и использовать его); не выполнено никогда.
   Если `message` принимает только строку и вычисляется при загрузке, написать текст по-русски и сообщить об этом в отчёте. Тексты: «Укажите телефон: почты нет, и магазину нужно с вами связаться», «Для цифровых товаров нужна почта: на неё придёт ссылка».

## Тесты
1. Письмо на `79161234567@cnt.me` не уходит, на `ada@cnt.me` уходит, на `123@cnt.me` уходит.
2. `test_account?('79990000101@cnt.me')` — true.
3. Новый покупатель с claims `79161234567@cnt.me` получает адрес `<sub>@no-email.id.cnt.me`. Существующий тест про `phone.id.cnt.me` (`customer_sign_in_spec.rb:56-62`) поменять так же: это сознательное изменение.
4. Повторный вход того же `sub` открывает тот же аккаунт.
5. Аккаунт с адресом `79161234567@cnt.me`, уже привязанный к `sub` A: вход с `sub` B и тем же адресом НЕ открывает его; у покупателя создаётся новый аккаунт, у продавца вход отклонён.
6. То же для сотрудника: тест на `StaffStrategy` (вызов `resolve_user` через `send` допустим) — чужой `sub` отклонён.
7. Приглашённый сотрудник или продавец с адресом `79161234567@cnt.me` без привязки: первый вход привязывается.
8. Обычная подтверждённая почта: привязка работает как раньше.
9. Корзина со служебной почтой и адресом без телефона: в `requirements` есть `phone`; с телефоном нет; с обычной почтой нет в обоих случаях.
10. Цифровой товар и служебная почта: есть требование `email`.

## Готово, когда
- `/private/tmp/claude-501/s/940315908972/scratchpad/spec.sh <корень worktree> spec/models/connect_id spec/requests/connect_id spec/requests/connect_market/checkout_contact_spec.rb spec/requests/connect_market/buyer_mcp_spec.rb spec/requests/connect_market/site_orders_spec.rb` → 0 failures (таймаут 600000)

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
