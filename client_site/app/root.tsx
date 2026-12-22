import { useEffect } from 'react'
import {
  isRouteErrorResponse,
  Link,
  Links,
  Meta,
  Outlet,
  Scripts,
  ScrollRestoration,
  useLoaderData,
} from 'react-router'
import { BottomNav } from '~/components/bottom-nav'
import { Footer } from '~/components/footer'
import { Header } from '~/components/header'
import { getCatalog } from '~/lib/catalog.server'
import { getSiteConfig } from '~/lib/config.server'
import { watchOutbox } from '~/lib/order-outbox'
import { getSite } from '~/lib/site.server'
import type { Route } from './+types/root'
import '@cnt-ai/connect-installments/styles.css'
import './app.css'

export const links: Route.LinksFunction = () => [
  { rel: 'icon', href: '/favicon.svg', type: 'image/svg+xml' },
]

export async function loader() {
  const catalog = await getCatalog()
  const settings = await getSite()
  return { categories: catalog.categories, config: getSiteConfig(settings), settings }
}

export function Layout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="ru">
      <head>
        <meta charSet="utf-8" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        <meta name="theme-color" content="#f3f4ef" />
        <Meta />
        <Links />
      </head>
      <body>
        {children}
        <ScrollRestoration />
        <Scripts />
      </body>
    </html>
  )
}

export default function App() {
  const { settings } = useLoaderData<typeof loader>()
  useEffect(() => watchOutbox(), [])
  return (
    <>
      {settings.announcement && (
        <p className="bg-ink px-4 py-2 text-center text-sm text-white">{settings.announcement}</p>
      )}
      <Header />
      <main>
        <Outlet />
      </main>
      <Footer />
      <BottomNav />
    </>
  )
}

export function ErrorBoundary({ error }: Route.ErrorBoundaryProps) {
  const notFound = isRouteErrorResponse(error) && error.status === 404
  const heading = notFound ? 'Страница не найдена' : 'Что-то пошло не так'
  return (
    <main className="mx-auto max-w-3xl px-4 pt-16 pb-24 text-center">
      <title>{`${heading} | MOVLAEV`}</title>
      <meta name="robots" content="noindex" />
      <h1 className="font-display text-3xl font-semibold tracking-[-0.04em]">{heading}</h1>
      <Link to="/catalog" className="mt-6 inline-block rounded-full bg-ink px-6 py-3 text-white">
        В каталог
      </Link>
    </main>
  )
}
