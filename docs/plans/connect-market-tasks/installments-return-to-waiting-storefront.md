# ТЗ: вернуться к подписанному договору из корзины и оформления
Статус: в работе
Исполнитель: implementer (haiku)

## Цель
Покупатель, который подписал договор рассрочки и закрыл страницу ожидания, видит в корзине и на странице оформления ссылку обратно к ней.

## Контекст
Репозиторий витрины. Корзина во время ожидания не меняется, а ссылка на страницу ожидания есть только в cookie `installment_return` с путём `/api/installments`: страницы её прочитать не могут, маршрут под этим путём может.
- Образец маршрута с ответами 400 и `NO_STORE`: `src/app/api/installments/programs/route.ts`.
- Чтение cookie: `src/app/api/installments/return/route.ts`, функции `decodeInstallmentReturn` и `installmentReturnPath`.
- Состояние оплаты: `getCheckoutPaymentSession(cartId, sessionId)` из `src/lib/data/payment.ts`.
- Образец компонента и его тестов: `src/components/installments/InstallmentCalculator.tsx`, `src/components/installments/__tests__/InstallmentCalculator.test.tsx`.

## Пять пунктов правила 12
- Одно действие: здесь только чтение и ссылка, сервер маркетплейса не меняется. Инструмент MCP не нужен: это адрес страницы этого же браузера.
- Ссылка: относительный путь к странице подтверждения этого сайта.
- Связь: нет ответа, ошибка или нет связи → блок не показывается, страница работает как раньше.
- Повтор безопасен: ничего не записывается.
- Секретов нет: в ответе только путь, который браузер уже открывал.

## Зона ответственности
Создать:
- `src/app/api/installments/pending/route.ts`
- `src/app/api/installments/pending/__tests__/route.test.ts`
- `src/components/installments/PendingInstallmentNotice.tsx`
- `src/components/installments/__tests__/PendingInstallmentNotice.test.tsx`

Изменить (только импорт и одна вставка в каждом):
- `src/app/[country]/[locale]/(storefront)/cart/page.tsx`
- `src/app/[country]/[locale]/(checkout)/checkout/[id]/CheckoutPageContent.tsx`

Всё остальное только читать. Нужен файл вне списка → стоп, сообщить.

## Шаги
1. `route.ts`: `export async function GET(request: NextRequest): Promise<Response>`.
   - `cart` из адреса проверь тем же `CART_ID_PATTERN` и ответом 400, что в `programs/route.ts`.
   - `const stored = decodeInstallmentReturn(request.cookies.get(INSTALLMENT_RETURN_COOKIE)?.value)`. Если `stored` пустой или `stored.cartId !== cart` → ответ `{ path: null }`, запроса к серверу нет.
   - `const result = await getCheckoutPaymentSession(stored.cartId, stored.sessionId)`. Если `!result.success` → 503 без тела.
   - Если `result.session.status === "processing"` → `{ path: installmentReturnPath(stored) }`, иначе `{ path: null }`.
   - Все ответы с заголовками `NO_STORE`.
2. `PendingInstallmentNotice.tsx`: `"use client"`, `export function PendingInstallmentNotice({ cartId }: { cartId: string })`.
   - `useLocale()`; если язык не `ru`, запроса нет и компонент возвращает `null`.
   - В `useEffect` с зависимостями `[cartId, enabled]`: сначала `setPath(null)`, затем `fetch(\`/api/installments/pending?cart=${encodeURIComponent(cartId)}\`, { cache: "no-store", signal })` с `AbortController`. При размонтировании или смене корзины запрос отменяется, поздний ответ не применяется.
   - Путь принимается, только если это строка, которая начинается с `/` и не начинается с `//`. Любая ошибка → блока нет.
   - Вид:
     ```tsx
     <div role="status" className="mb-6 rounded-xl border border-gray-200 bg-white p-4 text-sm text-gray-700">
       <p>Договор рассрочки по этой корзине уже подписан. Завершите покупку по нему.</p>
       <Link href={path} className="mt-2 inline-block font-medium text-gray-900 underline">
         Вернуться к договору
       </Link>
     </div>
     ```
     `Link` из `next/link`.
3. `cart/page.tsx`: вставь `<PendingInstallmentNotice cartId={cart.id} />` сразу после закрывающего `</h1>` заголовка `t("shoppingCart")`.
4. `CheckoutPageContent.tsx`: вставь `<PendingInstallmentNotice cartId={cart.id} />` прямо перед `<PaymentSection`, внутри того же родителя. Если родитель принимает только один элемент → стоп, сообщить.

## Тесты — написать
Маршрут (замени `@/lib/data/payment` через `vi.mock`):
1. Нет cookie → `{ path: null }`, `getCheckoutPaymentSession` не вызвана.
2. Cookie другой корзины → `{ path: null }`, не вызвана.
3. Состояние `processing` → путь `/ru/ru/confirm-payment/cart_abc123?session=ps_xyz789`.
4. Состояния `pending`, `completed`, `canceled`, `expired`, `failed` → `{ path: null }`.
5. `success: false` → 503. Неверный `cart` → 400.

Компонент:
6. Есть путь → текст и ссылка с этим `href`.
7. `{ path: null }`, ответ 503, ошибка сети → ничего не показано.
8. Путь `//evil.example` и `https://evil.example` → ничего не показано.
9. Язык `en` → `fetch` не вызван.

## ✅ Делать
- [ ] Комментарии в коде на английском, коротко — таково правило проекта.
- [ ] Проверить только свои файлы: `node_modules/.bin/vitest run <файлы>`, `node_modules/.bin/tsc --noEmit`, `node_modules/.bin/biome check <файлы>` — полный набор запускает оркестратор.

## ❌ Не делать
- [ ] Не менять файлы вне зоны и путь cookie — от него зависит возврат со страницы договора.
- [ ] Не использовать `npx`, не ставить пакеты, не коммитить и не пушить — это решает оркестратор.
- [ ] Не менять ожидания существующих тестов. Упал существующий тест → стоп, сообщить.
- [ ] Не писать «кредит», «проценты», Spree и имена партнёров.

## Стоп-условие
Шаг невыполним, файл вне зоны или ТЗ противоречит коду — остановись и сообщи.

## Готово, когда
- Свои тесты и тесты в `src/app/[country]/[locale]/(checkout)/checkout/[id]/__tests__` → exit 0; `tsc` → exit 0; `biome check` → exit 0.
- `git status --porcelain` показывает только шесть файлов зоны.

## Отчёт
Чеклист по разделам «Делать», «Не делать» и «Готово, когда» с доказательством у каждого пункта, изменённые файлы, отклонения, что не сделано.
