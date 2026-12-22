import { Link, useLocation } from 'react-router'
import { useCart } from '~/lib/cart'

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

const ITEMS = [
  {
    label: 'Главная',
    to: '/',
    active: (path: string) => path === '/',
    icon: (
      <Icon>
        <path d="M4 11 12 4l8 7v9h-5v-6H9v6H4v-9Z" />
      </Icon>
    ),
  },
  {
    label: 'Каталог',
    to: '/catalog',
    active: (path: string) => path.startsWith('/catalog') || path.startsWith('/product/'),
    icon: (
      <Icon>
        <rect x="4" y="4" width="6.5" height="6.5" rx="1.5" />
        <rect x="13.5" y="4" width="6.5" height="6.5" rx="1.5" />
        <rect x="4" y="13.5" width="6.5" height="6.5" rx="1.5" />
        <rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.5" />
      </Icon>
    ),
  },
  {
    label: 'Корзина',
    to: '/cart',
    active: (path: string) => path === '/cart',
    icon: (
      <Icon>
        <path d="M5 8h14l-1 12H6L5 8Z" />
        <path d="M9 8V6a3 3 0 0 1 6 0v2" />
      </Icon>
    ),
  },
]

export function BottomNav() {
  const location = useLocation()
  const { count } = useCart()

  return (
    <nav
      aria-label="Основное меню"
      className="fixed inset-x-0 bottom-0 z-40 border-line border-t bg-paper/95 backdrop-blur-md lg:hidden"
      style={{ paddingBottom: 'env(safe-area-inset-bottom)' }}
    >
      <ul className="grid grid-cols-3">
        {ITEMS.map((item) => {
          const active = item.active(location.pathname)
          return (
            <li key={item.to}>
              <Link
                to={item.to}
                aria-current={active ? 'page' : undefined}
                className={`flex h-16 flex-col items-center justify-center gap-0.5 text-[11px] ${active ? 'text-ink' : 'text-muted'}`}
              >
                <span className="relative">
                  {item.icon}
                  {item.to === '/cart' && count > 0 && (
                    <span className="absolute -top-1.5 -right-2.5 flex min-w-4 justify-center rounded-full bg-accent px-1 text-[10px] leading-4 text-white">
                      {count}
                    </span>
                  )}
                </span>
                {item.label}
              </Link>
            </li>
          )
        })}
      </ul>
    </nav>
  )
}
