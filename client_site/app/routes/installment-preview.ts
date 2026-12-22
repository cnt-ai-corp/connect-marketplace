import type { LoaderFunctionArgs } from 'react-router'
import { isPreviewCode, previewCookie } from '~/lib/installment.server'

const HEADERS = {
  'Cache-Control': 'no-store',
  'Referrer-Policy': 'no-referrer',
  'X-Robots-Tag': 'noindex',
}

// Turns this browser into a test buyer's browser: the code goes into a cookie, then the cart opens.
export function loader({ request }: LoaderFunctionArgs) {
  const code = new URL(request.url).searchParams.get('code') ?? ''
  if (!isPreviewCode(code)) return new Response(null, { status: 404, headers: HEADERS })
  return new Response(null, {
    status: 303,
    headers: { ...HEADERS, Location: '/cart', 'Set-Cookie': previewCookie(code) },
  })
}
