import type { InstallmentStatus } from './installments-client'

// The switch opens only for an approved agreement. Switching off is always allowed.
export function installmentsSwitchDisabled({
  enabled,
  status,
  isSwitching,
}: {
  enabled: boolean
  status: InstallmentStatus
  isSwitching: boolean
}): boolean {
  return isSwitching || (!enabled && status !== 'approved')
}

// Only an https address may be opened, so a bad answer cannot send the seller anywhere else.
export function httpsUrl(value: string): string | null {
  try {
    const url = new URL(value)
    return url.protocol === 'https:' ? url.href : null
  } catch {
    return null
  }
}
