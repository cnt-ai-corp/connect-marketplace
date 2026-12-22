import { httpsUrl, type ProgramView, toPrograms } from '~/lib/installment-view'
import { timeoutSignal } from '~/lib/timeout-signal'

// Only the browser calls these: the fetcher is passed in so tests can stand in for the network.
export type Fetcher = (input: string, init?: RequestInit) => Promise<Response>

export interface ProgramLine {
  variant_id: string
  quantity: number
}

export type StartOutcome =
  | { kind: 'redirect'; url: string; qr: boolean }
  | { kind: 'refused'; status: 400 | 403 | 422 }
  | { kind: 'unknown' }
  // Another tab has started a newer purchase: this page must not send its old key again.
  | { kind: 'superseded' }

const PROGRAMS_TIMEOUT_MS = 15_000
const START_TIMEOUT_MS = 20_000
const RETRY_PAUSE_MS = 10_000
const START_WINDOW_MS = 120_000
const JSON_HEADERS = { 'content-type': 'application/json' }

// null means the list is unknown now: the page offers to try again.
export async function loadPrograms(
  items: ProgramLine[],
  fetcher: Fetcher = fetch,
): Promise<ProgramView[] | null> {
  const timeout = timeoutSignal(PROGRAMS_TIMEOUT_MS)
  try {
    const response = await fetcher('/installment/programs', {
      method: 'POST',
      headers: JSON_HEADERS,
      body: JSON.stringify({ items }),
      signal: timeout.signal,
    })
    if (!response.ok) return null
    const data = (await response.json()) as { programs?: unknown } | null
    if (!Array.isArray(data?.programs)) return null
    return toPrograms(data.programs)
  } catch {
    return null
  } finally {
    timeout.clear()
  }
}

// The only relative address a start may answer with: a contract already paid opens the result page.
const RESULT_PATH = '/installment/result'

// One try. Only a 200 with an https address or the result page is a redirect; a refusal is final. Anything else is
// unknown: the contract may exist, so the caller must not treat it as a failure.
export async function startOnce(body: string, fetcher: Fetcher = fetch): Promise<StartOutcome> {
  const timeout = timeoutSignal(START_TIMEOUT_MS)
  try {
    const response = await fetcher('/installment/start', {
      method: 'POST',
      headers: JSON_HEADERS,
      body,
      signal: timeout.signal,
    })
    const { status } = response
    if (status === 400 || status === 403 || status === 422) {
      return { kind: 'refused', status }
    }
    if (status !== 200) return { kind: 'unknown' }
    const data = (await response.json()) as { redirectUrl?: unknown; qr?: unknown } | null
    const url = data?.redirectUrl === RESULT_PATH ? RESULT_PATH : httpsUrl(data?.redirectUrl)
    return url ? { kind: 'redirect', url, qr: data?.qr === true } : { kind: 'unknown' }
  } catch {
    return { kind: 'unknown' }
  } finally {
    timeout.clear()
  }
}

function pause(ms: number, signal: AbortSignal): Promise<void> {
  return new Promise((resolve) => {
    if (signal.aborted) return resolve()
    const finish = () => {
      clearTimeout(timer)
      signal.removeEventListener('abort', finish)
      resolve()
    }
    const timer = setTimeout(finish, ms)
    signal.addEventListener('abort', finish, { once: true })
  })
}

// Sends the same body again while the answer is unknown. Each repeat carries the same key, and `isCurrent` is checked
// before every send, so a key that another tab has replaced is never sent again. Stops with unknown after 120 seconds
// or when the page is left. A refusal, a redirect or a superseded key ends it at once.
export async function startUntilKnown(
  body: string,
  options: {
    onUnknown: () => void
    signal: AbortSignal
    fetcher?: Fetcher
    isCurrent?: () => boolean
  },
): Promise<StartOutcome> {
  const begin = Date.now()
  for (let attempt = 0; ; attempt += 1) {
    if (options.isCurrent && !options.isCurrent()) return { kind: 'superseded' }
    if (attempt > 0 && (options.signal.aborted || Date.now() - begin >= START_WINDOW_MS)) {
      return { kind: 'unknown' }
    }
    const outcome = await startOnce(body, options.fetcher)
    if (outcome.kind !== 'unknown') return outcome
    if (options.signal.aborted) return outcome
    options.onUnknown()
    await pause(RETRY_PAUSE_MS, options.signal)
  }
}
