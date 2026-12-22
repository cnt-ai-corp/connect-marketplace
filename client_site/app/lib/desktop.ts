// A computer with a fine pointer and a wide screen shows the QR code; a phone or a tablet opens the payment page itself.
export function isDesktop(): boolean {
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return false
  return window.matchMedia('(hover: hover) and (pointer: fine) and (min-width: 1024px)').matches
}
