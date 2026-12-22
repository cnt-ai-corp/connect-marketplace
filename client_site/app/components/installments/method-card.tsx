// The installment method as the buyer sees it. Plain props only: no requests, so a shared module can replace it later.
export function MethodCard({ title, text }: { title: string; text: string }) {
  return (
    <div className="rounded-3xl bg-card p-6">
      <h2 className="font-display text-xl font-semibold tracking-[-0.04em]">{title}</h2>
      <p className="mt-2 text-sm text-muted">{text}</p>
    </div>
  )
}
