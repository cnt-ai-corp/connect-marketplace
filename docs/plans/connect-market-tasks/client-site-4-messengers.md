# ТЗ client-site-4: чат владельца по номеру и иконки мессенджеров
Статус: принято
Исполнитель: haiku

## Цель
Обе кнопки корзины открывают чат владельца по номеру телефона с полным списком товаров, на кнопках фирменные иконки.

## Контекст
- Документация Telegram (core.telegram.org/api/links, Phone number links): `https://t.me/+<номер>?text=<текст>`. Адрес длиннее примерно 4096 символов получает ответ 400 (проверено).
- WhatsApp: `https://wa.me/<номер цифрами>?text=<текст>`, 40 позиций проходят.
- Контуры иконок (simple-icons, CC0): `whatsapp.svg` и `telegram.svg`, пути даны в задании исполнителю.

## Зона ответственности
Можно менять: `client_site/app/lib/config.server.ts`, `client_site/app/lib/order-message.ts`, `order-message.test.ts`, `client_site/app/routes/cart.tsx`, `client_site/README.md`, `client_site/.env.example`; новые `client_site/app/lib/config.test.ts`, `client_site/app/components/messenger-icons.tsx`.

## Шаги
1. `config.server.ts`, `OWNER_TELEGRAM`: значение после удаления пробелов, скобок, дефисов (обычного U+002D и неразрывного U+2011) подходит под `^\+?\d{10,15}$` → вернуть `+<цифры>`; иначе прежнее правило имени пользователя. Если `OWNER_TELEGRAM` пустой, а `OWNER_WHATSAPP` задан → вернуть `+<цифры WhatsApp>`.
2. `order-message.ts`: добавить
   - `export const TELEGRAM_TEXT_LIMIT = 3900` — предел длины `encodeURIComponent(text)`;
   - `export function buildShortOrderMessage(lines: CartLine[]): string` — заголовок «Здравствуйте! Хочу заказать:», пустая строка, по одной строке на товар `1. Свитшот серый, L, Серый — 2 шт.` (пустые размер и цвет пропустить), пустая строка, та же строка «Итого: …», что в полном сообщении;
   - `export function telegramOrder(lines: CartLine[], siteUrl: string): { text: string; needsPaste: boolean }` — полное сообщение, если влезает в предел; иначе короткое; если не влезает и оно → `{ text: 'Здравствуйте! Хочу сделать заказ, список отправлю следующим сообщением.', needsPaste: true }`.
   `telegramLink` не менять: `username` вида `+79990000000` уже даёт верный адрес.
3. `messenger-icons.tsx`: `WhatsAppIcon` и `TelegramIcon` — `<svg viewBox="0 0 24 24" width="22" height="22" fill="currentColor" aria-hidden="true">` с путём из файлов, путь скопировать дословно.
4. `cart.tsx`: заменить оба контурных SVG этими иконками. Цвета кнопок: WhatsApp фон `#1f8f4e`, Telegram фон `#1f7fb8`, текст белый (как сейчас). Ссылка WhatsApp — всегда полное сообщение; Telegram — `telegramOrder`.
5. `cart.tsx`: если `needsPaste`, по нажатию на Telegram вызвать `navigator.clipboard?.writeText(полное сообщение)` (ошибку поглотить через `.catch(() => {})`, переход не отменять), а под кнопками показать: «Список большой: он скопируется, вставьте его в чат Telegram.»
6. `README.md` и `.env.example`: `OWNER_TELEGRAM` — номер телефона или имя пользователя; пустое значение берёт номер из `OWNER_WHATSAPP`. Настоящий номер не вписывать.

## Тесты — написать
1. config: `+7 (999) 000-00-00` → `+79990000000`; номер с U+2011; `@shop_name` → `shop_name`; пустой Telegram при заданном WhatsApp; оба пустые → `''`. Переменные окружения после теста восстановить.
2. `telegramLink('Привет', '+79990000000', …)` → `https://t.me/+79990000000?text=…`.
3. `telegramOrder`: 1 строка → полное; 12 строк → короткое, в тексте есть все 12 товаров; 60 строк → `needsPaste: true`; длина закодированного текста во всех случаях ≤ 3900.

## ❌ Не делать
- [ ] не вписывать настоящий номер ни в один файл — репозиторий публичный
- [ ] не менять файлы вне зоны, не коммитить, не пушить

## Готово, когда
- `npm run typecheck`, `npm test`, `npm run build` → exit 0; Biome `check client_site` → без ошибок
- `git status --porcelain` показывает только файлы зоны

## Отчёт
Чеклист шагов и проверок с доказательством одной строкой, отклонения, путь worktree.
