import { useEffect, useRef, useState } from 'react'
import { type Calculated, type CalculatorLine, loadCalculator } from '~/lib/installment-calculator'

const DEBOUNCE_MS = 300
const REQUEST_TIMEOUT_MS = 15_000

interface Answer {
  key: string
  round: number
  data: Calculated | null
}

// The options for these lines. Old options disappear at once when the lines change, and a late answer is dropped.
// Returns null while there is no answer for the current lines, or when the calculator is not enabled.
export function useInstallmentCalculator(
  items: CalculatorLine[],
  enabled: boolean,
): Calculated | null {
  const key = JSON.stringify(items)
  const [answer, setAnswer] = useState<Answer | null>(null)
  const [refresh, setRefresh] = useState(0)
  const expiresAt = useRef(Number.NaN)

  useEffect(() => {
    if (!enabled) return
    const controller = new AbortController()
    let cancelled = false
    const timeout = setTimeout(() => controller.abort(), REQUEST_TIMEOUT_MS)
    const timer = setTimeout(() => {
      void loadCalculator(JSON.parse(key) as CalculatorLine[], controller.signal).then((data) => {
        clearTimeout(timeout)
        if (cancelled) return
        expiresAt.current = data?.validUntil ? Date.parse(data.validUntil) : Number.NaN
        setAnswer({ key, round: refresh, data })
      })
    }, DEBOUNCE_MS)
    return () => {
      cancelled = true
      clearTimeout(timer)
      clearTimeout(timeout)
      controller.abort()
    }
  }, [key, enabled, refresh])

  // Back on the tab after valid_until has passed: the options are asked for again.
  useEffect(() => {
    if (!enabled) return
    const onVisible = () => {
      if (document.visibilityState === 'visible' && Date.now() >= expiresAt.current) {
        setRefresh((count) => count + 1)
      }
    }
    document.addEventListener('visibilitychange', onVisible)
    return () => document.removeEventListener('visibilitychange', onVisible)
  }, [enabled])

  if (!enabled || answer === null || answer.key !== key) return null
  return answer.data
}
