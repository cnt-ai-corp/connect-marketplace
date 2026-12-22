import type { CatalogVariant } from '~/lib/types'

interface VariantPickerProps {
  variants: CatalogVariant[]
  color: string
  size: string
  onColor: (color: string) => void
  onSize: (size: string) => void
}

export function VariantPicker({ variants, color, size, onColor, onSize }: VariantPickerProps) {
  const colors = uniqueBy(
    variants.map((variant) => ({ name: variant.color, code: variant.colorCode })),
    (item) => item.name,
  ).filter((item) => item.name !== '')
  const sizes = uniqueBy(
    variants.map((variant) => variant.size),
    (item) => item,
  ).filter((item) => item !== '')

  const sizeInStock = (candidate: string) =>
    variants.some(
      (variant) => variant.color === color && variant.size === candidate && variant.inStock,
    )

  return (
    <div className="flex flex-col gap-6">
      {colors.length > 0 && (
        <div>
          <p className="text-base">
            Цвет: <strong className="font-semibold">{color}</strong>
          </p>
          <div role="radiogroup" aria-label="Цвет" className="mt-3 flex flex-wrap gap-3">
            {colors.map((item) => (
              <label key={item.name} className="relative inline-flex cursor-pointer">
                <input
                  type="radio"
                  name="color"
                  value={item.name}
                  checked={item.name === color}
                  onChange={() => onColor(item.name)}
                  className="peer sr-only"
                />
                <span
                  aria-hidden="true"
                  className="size-10 rounded-full border border-line peer-checked:ring-2 peer-checked:ring-ink peer-checked:ring-offset-2 peer-checked:ring-offset-paper peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-ink"
                  style={{ backgroundColor: item.code || undefined }}
                />
                <span className="sr-only">{item.name}</span>
              </label>
            ))}
          </div>
        </div>
      )}

      {sizes.length > 0 && (
        <div>
          <p className="text-base">
            Размер: <strong className="font-semibold">{size || 'не выбран'}</strong>
          </p>
          <div role="radiogroup" aria-label="Размер" className="mt-3 flex flex-wrap gap-2">
            {sizes.map((item) => {
              const available = sizeInStock(item)
              const checked = item === size
              return (
                <label
                  key={item}
                  className={`relative inline-flex ${available ? 'cursor-pointer' : 'cursor-not-allowed'}`}
                >
                  <input
                    type="radio"
                    name="size"
                    value={item}
                    checked={checked}
                    disabled={!available}
                    onChange={() => onSize(item)}
                    className="peer sr-only"
                  />
                  <span
                    className={`flex h-[52px] w-16 items-center justify-center rounded-xl border text-sm font-medium transition-colors peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-ink ${
                      checked
                        ? 'border-ink bg-ink text-white'
                        : available
                          ? 'border-line bg-white'
                          : 'border-line bg-white text-muted/50 line-through'
                    }`}
                  >
                    {item}
                  </span>
                </label>
              )
            })}
          </div>
        </div>
      )}
    </div>
  )
}

function uniqueBy<T, K>(items: T[], key: (item: T) => K): T[] {
  const seen = new Set<K>()
  return items.filter((item) => {
    const k = key(item)
    if (seen.has(k)) return false
    seen.add(k)
    return true
  })
}
