import { index, type RouteConfig, route } from '@react-router/dev/routes'

export default [
  index('routes/home.tsx'),
  route('catalog', 'routes/catalog.tsx'),
  route('catalog/:category', 'routes/catalog.tsx', { id: 'category' }),
  route('product/:slug', 'routes/product.tsx'),
  route('cart', 'routes/cart.tsx'),
  route('order', 'routes/order.ts'),
  route('installment', 'routes/installment.tsx'),
  route('installment/start', 'routes/installment-start.ts'),
  route('installment/status', 'routes/installment-status.ts'),
  route('installment/result', 'routes/installment-result.tsx'),
  route('installment/preview', 'routes/installment-preview.ts'),
  route('installment/programs', 'routes/installment-programs.ts'),
  route('installment/calculator', 'routes/installment-calculator.ts'),
  route('privacy', 'routes/privacy.tsx'),
  route('robots.txt', 'routes/robots.ts'),
  route('sitemap.xml', 'routes/sitemap.ts'),
  route('healthz', 'routes/healthz.ts'),
  route('*', 'routes/not-found.tsx'),
] satisfies RouteConfig
