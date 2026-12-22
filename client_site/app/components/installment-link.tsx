// Shown in the cart only when the marketplace offers installments for this site.
export function InstallmentLink({ available }: { available: boolean }) {
  if (!available) return null
  return (
    <a
      href="/installment"
      className="flex h-14 items-center justify-center rounded-full bg-ink font-medium text-white"
    >
      Купить в рассрочку
    </a>
  )
}
