# ТЗ: единые блоки рассрочки на двух сайтах
Статус: в работе
Исполнители: два haiku, части независимы

## Цель
Сайт продавца и витрина показывают рассрочку блоками из пакета `@cnt-ai/connect-installments` 0.1.0. Рассрочка остаётся выключенной.

## Контекст
- Архив: `cnt-ai-connect-installments-0.1.0.tgz`, SHA-256 `9407c5775c66bb133e0e67674cd4305fb348c681af6c60d08f34c0b7055e85e6`. Путь к нему даёт оркестратор.
- Пакет экспортирует `InstallmentOption`, `InstallmentResult`, `InstallmentDeclined`, типы и `styles.css`. Описание в `README.md` архива, свойства в `dist/types.d.ts`. Прочитай оба.
- Тексты в пакете только русские, суммы в рублях. Ссылки кнопок пакет принимает только с `https:`.
- В карточке пакета нет строки «Пример, срок вы выберете на следующем шаге», её выводит сайт.

## Общие шаги
1. Скопировать архив в `vendor/cnt-ai-connect-installments-0.1.0.tgz` своего проекта, сверить SHA-256, проверить `git check-ignore -v`: файл не должен быть в игноре.
2. Записать зависимость на файл из `vendor` и обновить lock-файл штатной командой: `npm install ./vendor/…` или `pnpm add ./vendor/…`. Другие зависимости не обновлять.
3. В `Dockerfile` скопировать `vendor` до каждой установки зависимостей, где сейчас копируются только `package.json` и lock-файл.

## Часть A. Сайт продавца (`client_site`)

### Зона ответственности
`client_site/vendor/`, `client_site/package.json`, `client_site/package-lock.json`, `client_site/Dockerfile`, `client_site/app/root.tsx` (одна строка импорта), `client_site/app/routes/installment.tsx`, `client_site/app/routes/installment-result.tsx`, `client_site/app/components/installments/`, `client_site/app/lib/installment-view.ts` и его тест, `client_site/app/routes/installment-start.test.ts`.

### Шаги
1. `root.tsx`: `import '@cnt-ai/connect-installments/styles.css'` перед `import './app.css'`.
2. `routes/installment.tsx`: `InstallmentOption` брать из пакета, свойства те же. Под списком карточек внутри `fieldset` вывести `<p className="text-xs text-muted">Пример, срок вы выберете на следующем шаге</p>`.
3. `routes/installment-result.tsx`: `InstallmentResult` и `InstallmentDeclined` брать из пакета. Перед каждым из них в разметке стоит `<h1 className="sr-only">Рассрочка</h1>`, видимые прежние `h1` и карточки вокруг `InstallmentDeclined` убрать: заголовок есть в блоке. `ResultCard` остаётся для прочих состояний, у него свой `h1`.
4. `continueUrl` для `InstallmentResult`: `` `${config.siteUrl}/catalog` ``. Для этого `outcome` получает `siteUrl` вторым аргументом.
5. Состояние `declined`: под блоком пакета вывести ссылку `/cart` «Вернуться в корзину» с классами `mt-6 inline-block rounded-full bg-ink px-6 py-3 text-white`.
6. Удалить `installment-option.tsx`, `installment-result.tsx`, `installment-declined.tsx`, `price-rows.tsx`. Удалить `priceLines` из `installment-view.ts` вместе с её тестами, если `grep` не находит других использований. `result-card.tsx` оставить.

### Тесты
1. `installments.test.ts` переписать под пакет: карточка — `input type="radio"` с именем, значением и отметкой; наценка 0 не выводится, наценка больше 0 выводится вместе с итогом; итог показывает номер заказа и ссылку только с `https:`; отказ `open` со ссылкой и без неё, `processing`, `closed`.
2. `installment-start.test.ts`: тело запроса к маркетплейсу не содержит полей с суммой, ценой, наценкой или комиссией, даже если их прислал браузер. Сумму считает сервер.

### Готово, когда
Все четыре шага проверки из `.github/workflows/client-site.yml` завершаются с кодом 0. После сборки `grep` находит `cnt-inst-option` в CSS из `build/client/assets`.

## Часть B. Витрина (репозиторий connect-market-storefront)

### Зона ответственности
`vendor/`, `package.json`, `pnpm-lock.yaml`, `Dockerfile`, `src/app/[country]/[locale]/layout.tsx` (одна строка импорта), `src/components/installments/InstallmentOption.tsx`, новый `src/components/installments/__tests__/InstallmentOption.test.tsx`, `src/lib/data/__tests__/payment-installments.test.ts`. Файлы `messages/` и `src/components/checkout/` правит другой исполнитель.

### Шаги
1. `layout.tsx`: `import "@cnt-ai/connect-installments/styles.css";` перед импортом `globals.css`.
2. `InstallmentOption.tsx`: экспорт и свойства прежние. Если `locale === "ru"`, `currency === "RUB"` и `program` равен `bnpl` или `murabaha`, вернуть `InstallmentOption` из пакета и под ним `<p className="mt-2 text-xs text-gray-500">{t("installmentExampleNote")}</p>`. Иначе прежняя разметка: пакет не переведён, а у витрины шесть языков.
3. `InstallmentSummary` на страницах заказа не менять: у этих страниц свой заголовок, а блок пакета повторил бы его.

### Тесты
1. `ru` и `RUB`: есть класс `cnt-inst-option`, радио отмечено, нажатие вызывает `onSelect` со значением, подпись про пример видна.
2. `en`, валюта `USD` и неизвестная программа: прежняя разметка, класса `cnt-inst-option` нет.
3. `payment-installments.test.ts`: при создании платежа витрина не передаёт наценку, комиссию или свою сумму рассрочки. Если витрина сейчас передаёт сумму, остановись и покажи это место.

### Готово, когда
`tsc --noEmit`, `biome check .`, `tsx scripts/check-locale-parity.ts`, `vitest run` завершаются с кодом 0.

## ✅ Делать (обе части)
- [ ] Комментарии по-английски и только там, где неочевидно.
- [ ] Каждый случай из «Тесты» покрыть тестом: приёмка идёт по ним.
- [ ] Показать `git diff --stat` lock-файла: в нём должен появиться только этот пакет.

## ❌ Не делать (обе части)
- [ ] Не менять файлы вне зоны: рядом работают другие.
- [ ] Не менять содержимое архива и не копировать его код в проект.
- [ ] Не включать рассрочку и не менять переменные окружения: включение решается отдельно.
- [ ] Не добавлять наценку, комиссию или расчёт сумм: их считает только шлюз.
- [ ] Не коммитить, не пушить, не обращаться к проду. Не публиковать пакет в npm.
- [ ] Не упоминать имя финансового партнёра и закрытый репозиторий: этот код открыт.

## Стоп-условие
Шаг невыполним, нужен файл вне зоны или ТЗ расходится с кодом → остановиться и сообщить.

## Отчёт
Чеклист по «Делать», «Не делать» и «Готово, когда» с доказательствами: команда и итоговая строка. Полный вывод только у упавших. Список файлов и отклонения.
