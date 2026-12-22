import { Link } from 'react-router'

// Offered after a declined installment. The cart stays as it was; no reason is given.
export function DeclinedNotice() {
  return (
    <div className="mt-6 flex justify-center">
      <Link to="/cart" className="inline-block rounded-full bg-ink px-6 py-3 text-white">
        Вернуться в корзину
      </Link>
    </div>
  )
}
