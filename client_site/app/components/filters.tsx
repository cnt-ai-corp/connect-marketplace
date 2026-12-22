import { useEffect, useState } from 'react'
import { Form, Link, useLocation, useSubmit } from 'react-router'
import type { CatalogQuery } from '~/lib/filter'

export function Filters({
  sizes,
  colors,
  query,
}: {
  sizes: string[]
  colors: { name: string; code: string }[]
  query: CatalogQuery
}) {
  const submit = useSubmit()
  const { search, pathname } = useLocation()
  const [wide, setWide] = useState(false)

  useEffect(() => {
    const media = window.matchMedia('(min-width: 1024px)')
    const update = () => setWide(media.matches)
    update()
    media.addEventListener('change', update)
    return () => media.removeEventListener('change', update)
  }, [])

  const selected = query.sizes.length + query.colors.length
  const hasChoice = selected > 0 || query.sort !== 'popular'
  const resetSearch = query.q ? `?q=${encodeURIComponent(query.q)}` : ''

  return (
    <details
      open={wide || undefined}
      className="rounded-[20px] bg-white/60 p-4 lg:sticky lg:top-6 lg:self-start lg:bg-transparent lg:p-0"
    >
      <summary className="flex cursor-pointer list-none items-center justify-between font-mono text-[11px] tracking-[0.12em] uppercase lg:hidden">
        <span>Фильтры</span>
        {selected > 0 && <span>{selected} выбрано</span>}
      </summary>

      <Form
        key={search}
        method="get"
        preventScrollReset
        onChange={(event) =>
          submit(event.currentTarget, { replace: true, preventScrollReset: true })
        }
        className="mt-4 flex flex-col gap-6 lg:mt-0"
      >
        {query.q && <input type="hidden" name="q" value={query.q} />}

        <label className="flex flex-col gap-2 text-sm">
          <span className="font-mono text-[11px] tracking-[0.12em] uppercase text-muted">
            Сортировка
          </span>
          <select
            name="sort"
            defaultValue={query.sort}
            className="rounded-full border border-line bg-white px-4 py-2.5"
          >
            <option value="popular">Популярные</option>
            <option value="price_asc">Сначала дешевле</option>
            <option value="price_desc">Сначала дороже</option>
          </select>
        </label>

        {sizes.length > 0 && (
          <fieldset>
            <legend className="mb-2 font-mono text-[11px] tracking-[0.12em] uppercase text-muted">
              Размер
            </legend>
            <div className="flex flex-wrap gap-2">
              {sizes.map((size) => (
                <label key={size} className="cursor-pointer">
                  <input
                    type="checkbox"
                    name="size"
                    value={size}
                    defaultChecked={query.sizes.includes(size)}
                    className="peer sr-only"
                  />
                  <span className="grid min-w-11 place-items-center rounded-full border border-line bg-white px-3 py-2 text-sm peer-checked:border-ink peer-checked:bg-ink peer-checked:text-white peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-ink">
                    {size}
                  </span>
                </label>
              ))}
            </div>
          </fieldset>
        )}

        {colors.length > 0 && (
          <fieldset>
            <legend className="mb-2 font-mono text-[11px] tracking-[0.12em] uppercase text-muted">
              Цвет
            </legend>
            <div className="flex flex-wrap gap-2">
              {colors.map((color) => (
                <label key={color.name} className="cursor-pointer">
                  <input
                    type="checkbox"
                    name="color"
                    value={color.name}
                    defaultChecked={query.colors.includes(color.name)}
                    className="peer sr-only"
                  />
                  <span className="flex items-center gap-2 rounded-full border border-line bg-white py-1.5 pr-3 pl-1.5 text-sm peer-checked:border-ink peer-checked:bg-ink peer-checked:text-white peer-focus-visible:outline-2 peer-focus-visible:outline-offset-2 peer-focus-visible:outline-ink">
                    <span
                      aria-hidden="true"
                      className="size-5 rounded-full border border-line"
                      style={{ backgroundColor: color.code }}
                    />
                    {color.name}
                  </span>
                </label>
              ))}
            </div>
          </fieldset>
        )}

        <noscript>
          <button type="submit" className="rounded-full bg-ink px-5 py-2.5 text-white">
            Показать
          </button>
        </noscript>
      </Form>

      {hasChoice && (
        <Link
          to={{ pathname, search: resetSearch }}
          className="mt-4 inline-block text-sm underline underline-offset-4"
        >
          Сбросить
        </Link>
      )}
    </details>
  )
}
