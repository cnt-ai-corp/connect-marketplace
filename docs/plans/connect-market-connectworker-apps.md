# Connect Market в «Приложениях» ConnectWorker

Дата: 2026-12-16. Источник требований: `openbot/research/18-connect-services-standard.md` (девять обязательных пунктов и порядок заявки).

## Статус

Реализовано 2026-12-16 в `deploy/connect-market/server`: регистрация клиентов (`POST /oauth/register`, белый список ConnectWorker и loopback), `resource` = адрес MCP (старый путь `/api/v3/store` тоже принимается), well-known на корне и для `/mcp`, `scope="shop"` в `WWW-Authenticate`, публичный логотип `/api/v3/brand/connect-market-mark.svg`, справка для людей по `GET /api/v3/store/mcp`. Клиенты с регистрацией получают только scope `shop` и не доходят до согласия персонала. Нового сервиса маршрутов не нужно: `/oauth`, `/.well-known`, `/api/v3` уже идут в Rails.

## Что подключаем

В «Приложения» ConnectWorker подходит только **MCP покупателя**: `https://market.cnt.me/api/v3/store/mcp`. Он личный и работает от имени покупателя.

- MCP сотрудника платформы (`/api/v3/admin/mcp`) не выставляем: это роль «персонал», ей не место в общем каталоге.
- MCP продавца (`/api/v3/seller/mcp`) входит только по ключу `csk_…`, OAuth нет. Для каталога не подходит (см. пункты 2–7 ниже).

## Проверка по девяти пунктам (вживую, 2026-12-16)

| № | Требование | Состояние | Что сделать |
|---|---|---|---|
| 1 | MCP по адресу `https://<сервис>.cnt.me/mcp`, TLS | ⚠️ Работает, адрес другой: `market.cnt.me/api/v3/store/mcp`. `market.cnt.me/mcp` отдаёт 307 на страницу «не найдено» | Допустимо оставить длинный адрес: ConnectWorker принимает любой постоянный URL. Короткий псевдоним `/mcp` по желанию |
| 2 | `401` + `WWW-Authenticate: Bearer resource_metadata=…` | ✅ Store и admin: `resource_metadata="https://market.cnt.me/api/v3/oauth/protected-resource/store"` | — |
| 3 | PRM (RFC 9728) на `/.well-known/oauth-protected-resource` **и** `/…/mcp`; `resource` равен MCP-адресу | ❌ Оба `/.well-known/…` дают 404. PRM лежит только по пути из заголовка. `resource` = `https://market.cnt.me/api/v3/store` (не адрес MCP) | Добавить well-known маршруты с путём MCP; решить, делать ли `resource` равным MCP-адресу (влияет на аудиторию токена, п. 7) |
| 4 | Метаданные AS (RFC 8414): `registration_endpoint`, S256, `none` | ⚠️ `/.well-known/oauth-authorization-server` есть: S256 ✅, `none` ✅, **`registration_endpoint` нет** | Добавить `registration_endpoint` |
| 5 | DCR пускает ConnectWorker (точный callback + loopback), клиент `none` + PKCE | ❌ `POST /oauth/register` — 404. DCR нет. Клиенты только заранее заведены (Claude, ChatGPT, Cursor, задача `connect_market:mcp_clients`) | Главная работа: DCR с белым списком адресов возврата. Либо внести ConnectWorker как заранее заведённого клиента (быстро, но по стандарту ConnectWorker сам регистрируется, и без DCR шаг 4 у него упадёт) |
| 6 | Вход через Connect ID, согласие показывает «ConnectWorker» | ⚠️ Вход через Connect ID есть (витрина), согласие на `/account/agents/authorize`. Имя клиента берётся из регистрации: нужна запись `ConnectWorker` | Проверить в браузере после DCR |
| 7 | `refresh_token` с ротацией, `resource` (RFC 8707), `revocation_endpoint` | ✅ по коду и метаданным: `refresh_token` в grant types, `resource_indicators_supported: true`, `revocation_endpoint` есть, в Doorkeeper включён `use_refresh_token` | Живая проверка «через час без нового входа» |
| 8 | Понятные английские `name`/`description`; `readOnlyHint`, `destructiveHint` | ✅ Адаптер `Spree::Mcp::ToolAdapter` выставляет `read_only_hint = !mutating?` и `destructive_hint = destructive?` | Свериться со списком из 12 инструментов: изменение корзины не удаляет данные, `remove_cart_item` спорный |
| 9 | Личный и организационный аккаунт, права = права человека | ✅ Токен принадлежит покупателю, инструменты ходят в Store API как этот клиент, сервисного доступа нет | — |

## Что ещё нужно для карточки

- Логотип: `https://market.cnt.me/favicon.svg` — **404**. SVG-мастер есть в `deploy/connect-market/brand/favicon.svg`. Нужно отдать его с публичного адреса.
- Документация: `https://market.cnt.me/` отдаёт 307 (редирект на язык). Нужна страница для людей и `resource_documentation` в PRM на неё. Документ есть в репозитории: `deploy/connect-market/docs/mcp/buyers.ru.md`. Его надо опубликовать.
- Название и описания (заготовка ниже).

## Итог

Подходим по пунктам 2, 7, 8, 9 и частично 4, 6. **Не проходим по пунктам 3 и 5**: нет well-known-метаданных на корне и нет динамической регистрации клиентов. Пока их нет, ConnectWorker не сможет подключить нас кнопкой («Сервис не позволил ConnectWorker зарегистрироваться»).

## План работ (по правилам проекта: RFC → task briefs → релиз)

1. RFC о DCR (RFC 7591) для публичных клиентов: белый список адресов возврата (ConnectWorker — точное совпадение, loopback), `registration_endpoint` в метаданных, ограничение числа регистраций. Расширение в `deploy/connect-market/server`, без правок `spree/`. В `6.0-mcp-oauth.md` DCR и CIMD сейчас отложены; это решение надо пересмотреть, не нарушая раздел «Constraints on Current Work».
2. Well-known PRM на `/.well-known/oauth-protected-resource` и `/.well-known/oauth-protected-resource/api/v3/store/mcp`.
3. Публичный логотип и страница документации.
4. Спеки (request specs на DCR, PRM, 401) и релиз через `connect-cloud-deploy.yml`.
5. Живая проверка: регистрация ConnectWorker даёт 201, вход через Connect ID, вызов `search_products`, повтор через час.
6. Заявка в `worker` с выводом проверки.

## Ответы сессии worker (2026-12-16)

- Well-known на корне не блокирует (ConnectWorker читает `resource_metadata` из заголовка), но стандарт требует оба пути: делаем.
- **Блокирует:** `resource` в PRM должен совпадать с адресом MCP. Сейчас `https://market.cnt.me/api/v3/store`, нужно `https://market.cnt.me/api/v3/store/mcp`, иначе ошибка «sign-in is for a different address». Это меняет аудиторию токена (пункт 7) и проверку `store_resource?` в `BuyerMcpController`.
- Заранее заведённый клиент не подходит: нужна DCR. Белый список: точный `https://my.worker.cnt.me/api/plugins/oauth/callback` и loopback (`localhost`, `127.0.0.1`, `[::1]`, любой порт), клиент `none`.
- ConnectWorker шлёт в `/authorize` весь `scopes_supported` и `resource`. Для refresh по `offline_access` внести его в список.

## Заготовка заявки на карточку

- MCP: `https://market.cnt.me/api/v3/store/mcp`
- Название: Connect Market / Connect Market
- Описание ru: Искать товары, собирать корзину и смотреть заказы в Connect Market
- Описание en: Search products, build a cart and track orders in Connect Market
- Логотип: `deploy/connect-market/brand/favicon.svg` (после публикации — публичный адрес)
- Документация: страница на основе `deploy/connect-market/docs/mcp/buyers.ru.md`
- Для кого: личный сервис (покупатель); оплату человек делает сам по ссылке
- Контакт: сессия connect-marketplace, репозиторий connect-marketplace
