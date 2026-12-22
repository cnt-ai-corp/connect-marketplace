import type { Stage } from '~/lib/loading-stage'

const PAYMENT_COLUMNS = [1, 2, 3, 4]

interface InstallmentSkeletonProps {
  stage: Stage
  onRetry: () => void
}

// The frame is the same as the ready page's, so the page does not jump when the answer comes or the wait gets long.
export function InstallmentSkeleton({ stage, onRetry }: InstallmentSkeletonProps) {
  return (
    <section className="mx-auto max-w-[1280px] px-4 pt-6 pb-28 md:pt-12 lg:px-8">
      <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">Оформление</h1>
      <div className="mt-6 md:grid md:grid-cols-[1fr_400px] md:items-start md:gap-8">
        <div className="flex flex-col gap-6">
          <h2 className="mb-3 font-display text-xl font-semibold tracking-[-0.04em]">Рассрочка</h2>
          <div
            aria-busy="true"
            className="flex min-h-96 flex-col gap-4 rounded-3xl bg-card p-6 md:rounded-[32px]"
          >
            {stage !== 'quiet' && (
              <>
                <div
                  aria-hidden="true"
                  className="h-6 w-1/2 animate-pulse rounded-full bg-line motion-reduce:animate-none"
                />
                <div aria-hidden="true" className="grid grid-cols-4 gap-2">
                  {PAYMENT_COLUMNS.map((column) => (
                    <div
                      key={column}
                      className="h-16 animate-pulse rounded-2xl bg-line motion-reduce:animate-none"
                    />
                  ))}
                </div>
                <div
                  aria-hidden="true"
                  className="h-5 w-1/3 animate-pulse rounded-full bg-line motion-reduce:animate-none"
                />
                {stage === 'skeleton' && (
                  <p role="status" className="text-muted">
                    Загружаем условия рассрочки…
                  </p>
                )}
                {stage === 'slow' && (
                  <>
                    <p role="status" className="text-muted">
                      Соединение медленное.
                    </p>
                    <button
                      type="button"
                      onClick={onRetry}
                      className="min-h-11 w-fit rounded-full bg-ink px-6 py-3 text-white"
                    >
                      Повторить
                    </button>
                  </>
                )}
              </>
            )}
          </div>
        </div>
      </div>
    </section>
  )
}
