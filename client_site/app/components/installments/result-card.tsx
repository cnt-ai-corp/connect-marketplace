// The outcome of an installment purchase. Plain props only: no requests inside.
export function ResultCard({
  title,
  text,
  orderNumber,
}: {
  title: string
  text: string
  orderNumber?: string | null
}) {
  return (
    <div className="rounded-3xl bg-card p-6 text-center md:rounded-[32px]">
      <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">{title}</h1>
      <p aria-live="polite" className="mt-4 text-muted">
        {text}
      </p>
      {orderNumber && <p className="mt-4 font-mono text-sm">Заказ {orderNumber}</p>}
    </div>
  )
}
