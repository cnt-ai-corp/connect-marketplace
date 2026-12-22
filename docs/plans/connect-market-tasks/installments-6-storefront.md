# ТЗ installments-6: рассрочка на витрине market.cnt.me
Статус: в работе
Исполнитель: haiku
Репозиторий витрины `connect-market-storefront`, не маркетплейс. Правила: его `AGENTS.md` и `CONNECT_MARKET.md`.

## Факты
Способ оплаты приходит с `type: "installments"`, `session_required: true`. `external_data.redirect_url` в сессии оплаты: адрес, куда уходит вся страница. `carts.paymentSessions.complete` только читает статус: `pending` ждём подпись, `processing` подписано и оформляется, `completed` готово, `failed/canceled/expired` не оформлено.

## Шаги
1. `src/lib/utils/payment-gateway.ts`: `GatewayId` и карта, ключ `installments`.
2. `src/components/checkout/InstallmentsPaymentForm.tsx`: текст «Вы перейдёте на страницу рассрочки Connect, выберете срок и подпишете договор». Handle как у других форм; `confirmPayment(returnUrl)` делает `window.location.assign(redirect_url)`, только для `https:`. Встроить в `PaymentSection.tsx` рядом с PayPal. Адрес возврата назначает сервер маркетплейса, он всегда один: `/api/installments/return`. Перед переходом server action записывает cookie `installment_return` (`HttpOnly; Secure; SameSite=Lax; Path=/api/installments; Max-Age=86400`) со страной, языком, id корзины и id сессии.
   Новый `src/app/api/installments/return/route.ts` (GET) читает cookie, проверяет каждое поле по формату и отвечает 303 на `/<country>/<locale>/confirm-payment/<cartId>?session=<sessionId>`; cookie нет или формат неверен → `/`. Адрес перенаправления только относительный к своему сайту. Проверь в `src/proxy.ts`, что matcher не трогает `/api`.
   Сессия для рассрочки создаётся только после нажатия «Оформить», а не при выборе способа: иначе каждый просмотр создаёт операцию и занимает товар.
3. `confirm-payment/[id]/page.tsx`: для рассрочки `pending` и `processing` не ошибка. Показать «Ждём подписи договора» или «Договор подписан, оформление завершается», повторять проверку раз в 3 секунды до 2 минут, затем «Оформление продолжается, заказ появится в вашем кабинете» и ссылку. `completed` → обычная страница заказа. `failed/canceled/expired` → назад в оформление с текстом «Рассрочка не оформлена». Поведение других способов не менять. `confirmPaymentAndCompleteCart` в `src/lib/data/payment.ts` вернёт новый вариант `{ success: false, pending: true, status }`.
4. На странице заказа для этого способа «Оформлено в рассрочку», не «Оплачено»: `src/components/order/PaymentInfo.tsx` и место, где выводится статус оплаты.
5. Способ `direct_to_seller` (`session_required: false`) работает обычным прямым путём; проверить, что название и описание видны.
6. Тексты во все файлы `messages/`, где есть соседние ключи; русский и английский точно, остальные перевести.

## Тесты
Vitest рядом с существующими: карта способа; `pending` не ошибка; отказ возвращает в оформление; не-https адрес не открывается; маршрут возврата: верная cookie, нет cookie, испорченная cookie; Stripe, Adyen и PayPal не изменились.

## Не делать
Не коммитить, не пушить, не менять версии пакетов, не показывать слово Spree и название финансового партнёра.

## Готово, когда
Проверки из `package.json` (типы, тесты, Biome) → exit 0. Отчёт: чеклист с доказательствами, `git status --porcelain`.
