export interface InstallmentDeclinedProps {
  state: 'open' | 'processing' | 'closed'
  resumeUrl?: string
}

// The heading («Рассрочка не оформлена») is written by the page; these lines complete the sentence.
const COPY = {
  open: 'Заказ сохранён. Продолжите оформление.',
  processing: 'Оформление проверяется, продавец свяжется с вами.',
  closed: 'Заказ сохранён. Выберите другой способ.',
} as const

// The installment is not active. Plain props only; `resumeUrl` is shown only when it is set.
export function InstallmentDeclined({ state, resumeUrl }: InstallmentDeclinedProps) {
  return (
    <div className="mt-6 flex flex-col items-center gap-4 text-center">
      <p className="text-muted">{COPY[state]}</p>
      {state === 'open' && resumeUrl && (
        <a
          href={resumeUrl}
          rel="noopener noreferrer"
          className="inline-flex h-14 items-center justify-center rounded-full bg-ink px-8 font-medium text-white"
        >
          Продолжить
        </a>
      )}
      {state === 'closed' && (
        <a href="/cart" className="inline-block rounded-full bg-ink px-6 py-3 text-white">
          Вернуться в корзину
        </a>
      )}
    </div>
  )
}
