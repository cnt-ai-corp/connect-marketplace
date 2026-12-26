import type { InstallmentState, InstallmentStatus } from '~/lib/installment.server'

// What the result page knows: a state from the marketplace, «checking» while it cannot be reached, or null for no purchase in this browser.
export type ResultView = InstallmentState | { status: 'checking'; order_number: null } | null

export interface Copy {
  title: string
  text: string
}

const COPY: Record<InstallmentStatus, (state: InstallmentState) => Copy> = {
  waiting: () => ({
    title: 'Ждём подпись договора',
    text: 'Завершите оформление в открытом окне. Эта страница обновится сама.',
  }),
  finishing: () => ({
    title: 'Оформление проверяется',
    text: 'Это занимает немного времени. Страница обновится сама.',
  }),
  completed: (state) => ({
    title: 'Заказ оформлен в рассрочку',
    text: state.order_number
      ? `Номер заказа: ${state.order_number}. Продавец свяжется с вами по доставке.`
      : 'Продавец свяжется с вами по доставке.',
  }),
  declined: () => ({
    title: 'Рассрочка не оформлена',
    text: 'Корзина сохранена. Выберите другой способ.',
  }),
  checking: () => ({
    title: 'Оформление проверяется',
    text: 'Продавец свяжется с вами.',
  }),
}

export const NOT_FOUND_COPY: Copy = {
  title: 'Не нашли оформление в этом браузере',
  text: 'Напишите продавцу, он поможет найти заказ.',
}

// The deadline passed: the contract was never signed, so the buyer may start again.
const EXPIRED_COPY: Copy = {
  title: 'Срок вышел',
  text: 'Договор не оформлен. Корзина сохранена, можно создать заново.',
}

// The buyer has not finished signing yet: the page keeps checking and offers to continue.
const UNFINISHED_COPY: Copy = {
  title: 'Оформление не закончено',
  text: 'Продолжите, чтобы закончить покупку.',
}

// The contract was completed and later returned: the seller gives back the first payment, the partner the rest.
function returnedCopy(state: InstallmentState): Copy {
  return {
    title: 'Возврат оформлен',
    text: state.order_number
      ? `Номер заказа: ${state.order_number}. Первый взнос, если вы его передавали, возвращает продавец. Остальное уплаченное возвращает партнёр рассрочки.`
      : 'Первый взнос, если вы его передавали, возвращает продавец. Остальное уплаченное возвращает партнёр рассрочки.',
  }
}

// A status this site does not know yet is shown as «checking», never as an error.
export function resultCopy(view: ResultView): Copy {
  if (view === null) return NOT_FOUND_COPY
  const state = view as InstallmentState
  if (state.status === 'declined' && state.expired === true) return EXPIRED_COPY
  if (state.status === 'finishing' && state.awaiting_customer === true) return UNFINISHED_COPY
  if (state.status === 'completed' && state.returned === true) return returnedCopy(state)
  const known = Object.hasOwn(COPY, view.status) ? view.status : 'checking'
  return COPY[known](state)
}

// The contract is signed and the marketplace waits for the first payment: the buyer hands it to the seller.
export function waitsForDownPayment(view: ResultView): boolean {
  if (view === null) return false
  const state = view as InstallmentState
  const down = state.down_payment
  return (
    state.status === 'finishing' &&
    typeof down === 'object' &&
    down !== null &&
    Number.isInteger(down.amount) &&
    down.amount > 0
  )
}

// Once a purchase is completed or declined, the page stops polling and the attempt key is no longer needed.
export function isFinished(view: ResultView): boolean {
  return view !== null && (view.status === 'completed' || view.status === 'declined')
}
