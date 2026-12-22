const NBSP = '\u00a0'

export function formatPrice(minor: number): string {
  const rubles = Math.floor(minor / 100)
  const grouped = String(rubles).replace(/\B(?=(\d{3})+(?!\d))/g, NBSP)
  return `${grouped}${NBSP}₽`
}

// Whole kopecks in, whole-number arithmetic only: a round amount reads as formatPrice does, otherwise «1 234,50 ₽».
export function formatKopecks(minor: number): string {
  const kopecks = minor % 100
  if (kopecks === 0) return formatPrice(minor)
  const rubles = Math.floor(minor / 100)
  const grouped = String(rubles).replace(/\B(?=(\d{3})+(?!\d))/g, NBSP)
  return `${grouped},${String(kopecks).padStart(2, '0')}${NBSP}₽`
}

export function plural(n: number, one: string, few: string, many: string): string {
  const mod10 = n % 10
  const mod100 = n % 100
  if (mod10 === 1 && mod100 !== 11) return one
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return few
  return many
}
