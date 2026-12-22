import type { ResultView } from '~/lib/installment-copy'
import type { Fetcher } from '~/lib/installment-request'
import { timeoutSignal } from '~/lib/timeout-signal'

const STATUS_TIMEOUT_MS = 15_000
const FAST_UNTIL_MS = 120_000
const SLOW_UNTIL_MS = 600_000
const FAST_DELAY_MS = 5_000
const SLOW_DELAY_MS = 15_000
const DOWN_PAYMENT_DELAY_MS = 60_000
const DOWN_PAYMENT_UNTIL_MS = 3_600_000

// The wait before the next status check, from the time since the page opened. null means stop checking automatically.
// While the down payment is awaited, the check comes every minute for an hour, then stops.
export function nextPollDelay(elapsedMs: number, waitsForDownPayment = false): number | null {
  if (waitsForDownPayment) return elapsedMs < DOWN_PAYMENT_UNTIL_MS ? DOWN_PAYMENT_DELAY_MS : null
  if (elapsedMs < FAST_UNTIL_MS) return FAST_DELAY_MS
  if (elapsedMs < SLOW_UNTIL_MS) return SLOW_DELAY_MS
  return null
}

export type PollAnswer = { kind: 'view'; view: ResultView } | { kind: 'failed' }

// 404 means the purchase is not known to this browser: the answer is no purchase (null), not a failure.
export async function readStatus(fetcher: Fetcher = fetch): Promise<PollAnswer> {
  const timeout = timeoutSignal(STATUS_TIMEOUT_MS)
  try {
    const response = await fetcher('/installment/status', {
      cache: 'no-store',
      headers: { accept: 'application/json' },
      signal: timeout.signal,
    })
    if (response.status === 404) return { kind: 'view', view: null }
    if (!response.ok) return { kind: 'failed' }
    return { kind: 'view', view: (await response.json()) as ResultView }
  } catch {
    return { kind: 'failed' }
  } finally {
    timeout.clear()
  }
}
