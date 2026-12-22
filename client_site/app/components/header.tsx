import { useState } from 'react'
import {
  Form,
  Link,
  useLocation,
  useNavigate,
  useRouteLoaderData,
  useSearchParams,
} from 'react-router'
import { useCart } from '~/lib/cart'
import type { CatalogCategory, SiteConfig } from '~/lib/types'

type RootData = { categories: CatalogCategory[]; config: SiteConfig }

const BACK_PATHS = /^\/(product\/|cart)/

function Icon({ children }: { children: React.ReactNode }) {
  return (
    <svg
      aria-hidden="true"
      viewBox="0 0 24 24"
      width="24"
      height="24"
      fill="none"
      stroke="currentColor"
      strokeWidth="1.75"
      strokeLinecap="round"
      strokeLinejoin="round"
    >
      {children}
    </svg>
  )
}

function SearchIcon() {
  return (
    <Icon>
      <circle cx="11" cy="11" r="7" />
      <path d="m20 20-3.5-3.5" />
    </Icon>
  )
}

function BagIcon() {
  return (
    <Icon>
      <path d="M5 8h14l-1 12H6L5 8Z" />
      <path d="M9 8V6a3 3 0 0 1 6 0v2" />
    </Icon>
  )
}

function BackIcon() {
  return (
    <Icon>
      <path d="M15 5l-7 7 7 7" />
    </Icon>
  )
}

function CartBadge({ count }: { count: number }) {
  if (count === 0) return null
  return (
    <span className="ml-1 inline-flex min-w-5 justify-center rounded-full bg-accent px-1.5 text-xs leading-5 text-white">
      {count}
    </span>
  )
}

function BackButton() {
  const navigate = useNavigate()
  const location = useLocation()
  if (!BACK_PATHS.test(location.pathname)) return null

  const onBack = () => {
    const idx = window.history.state?.idx
    if (idx === 0 || idx === undefined || idx === null) {
      navigate('/catalog')
    } else {
      navigate(-1)
    }
  }

  return (
    <button
      type="button"
      onClick={onBack}
      aria-label="Назад"
      className="-ml-3 inline-flex size-11 items-center justify-center rounded-full lg:hidden"
    >
      <BackIcon />
    </button>
  )
}

function MobileSearch({ open, initialQuery }: { open: boolean; initialQuery: string }) {
  if (!open) return null
  return (
    <Form
      action="/catalog"
      method="get"
      role="search"
      className="border-line border-t bg-paper px-4 py-3 lg:hidden"
    >
      <input
        name="q"
        type="search"
        defaultValue={initialQuery}
        placeholder="Поиск по товарам"
        aria-label="Поиск по товарам"
        className="h-11 w-full rounded-full border border-line bg-white px-4 text-base outline-none focus:border-ink"
      />
    </Form>
  )
}

export function Header() {
  const root = useRouteLoaderData<RootData>('root')
  const categories = root?.categories ?? []
  const location = useLocation()
  const [params] = useSearchParams()
  const { count } = useCart()
  const query = params.get('q') ?? ''
  const mobileSearchKey = `${location.pathname}?${query}`
  const activeCategory = location.pathname.match(/^\/catalog\/([^/]+)/)?.[1] ?? ''
  const [searchOpen, setSearchOpen] = useMobileSearch(mobileSearchKey)

  return (
    <header className="sticky top-0 z-40 border-line border-b bg-paper/90 backdrop-blur-md">
      <div className="mx-auto hidden max-w-[1280px] flex-col gap-3 px-4 pt-4 pb-3 lg:flex lg:px-8">
        <div className="flex items-center gap-6">
          <Link to="/" className="font-display text-xl font-extrabold tracking-[0.3em]">
            MOVLAEV
          </Link>
          <Form action="/catalog" method="get" role="search" className="relative flex-1">
            <input
              name="q"
              type="search"
              defaultValue={query}
              placeholder="Поиск по товарам"
              aria-label="Поиск по товарам"
              className="h-11 w-full rounded-full border border-line bg-white pr-12 pl-5 text-sm outline-none focus:border-ink"
            />
            <button
              type="submit"
              aria-label="Искать"
              className="absolute top-1/2 right-2 inline-flex size-9 -translate-y-1/2 items-center justify-center rounded-full"
            >
              <SearchIcon />
            </button>
          </Form>
          <Link
            to="/cart"
            className="inline-flex h-11 items-center gap-1 font-mono text-xs uppercase tracking-[0.12em]"
          >
            <BagIcon />
            Корзина
            <CartBadge count={count} />
          </Link>
        </div>
        <nav
          aria-label="Категории"
          className="flex flex-wrap gap-x-6 gap-y-1 font-mono text-[13px] uppercase tracking-[0.12em]"
        >
          <Link
            to="/catalog"
            className={
              activeCategory === '' && location.pathname === '/catalog'
                ? 'border-ink border-b'
                : 'text-muted'
            }
          >
            Все
          </Link>
          {categories.map((category) => (
            <Link
              key={category.slug}
              to={`/catalog/${category.slug}`}
              aria-current={activeCategory === category.slug ? 'page' : undefined}
              className={activeCategory === category.slug ? 'border-ink border-b' : 'text-muted'}
            >
              {category.name}
            </Link>
          ))}
        </nav>
      </div>

      <div className="flex h-14 items-center justify-between px-2 lg:hidden">
        <div className="w-11">
          <BackButton />
        </div>
        <Link to="/" className="font-display text-lg font-extrabold tracking-[0.3em]">
          MOVLAEV
        </Link>
        <button
          type="button"
          aria-label="Поиск"
          aria-expanded={searchOpen}
          aria-controls="mobile-search"
          onClick={() => setSearchOpen(!searchOpen)}
          className="inline-flex size-11 items-center justify-center rounded-full"
        >
          <SearchIcon />
        </button>
      </div>
      <div id="mobile-search">
        <MobileSearch key={mobileSearchKey} open={searchOpen} initialQuery={query} />
      </div>
    </header>
  )
}

// Closes the mobile search field whenever the page or query changes.
function useMobileSearch(key: string) {
  const [state, setState] = useState<{ key: string; open: boolean }>({ key, open: false })
  const open = state.key === key && state.open
  return [open, (value: boolean) => setState({ key, open: value })] as const
}
