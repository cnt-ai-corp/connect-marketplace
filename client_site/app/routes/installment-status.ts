import type { LoaderFunctionArgs } from 'react-router'
import { installmentStatus, readInstallmentToken, readPreviewCode } from '~/lib/installment.server'
import { empty } from '~/lib/json-request.server'

const NO_STORE = { 'Cache-Control': 'no-store' }

// The purchase is read from the browser's cookie only. The answer has the state and the order number, never the token.
export async function loader({ request }: LoaderFunctionArgs) {
  const token = readInstallmentToken(request)
  if (!token) return new Response(null, { status: 404, headers: NO_STORE })

  try {
    const state = await installmentStatus(token, readPreviewCode(request))
    if (!state) return new Response(null, { status: 404, headers: NO_STORE })
    return Response.json(state, { headers: NO_STORE })
  } catch {
    console.error('The marketplace did not return the installment status')
    return new Response(null, { status: 503, headers: NO_STORE })
  }
}

export function action() {
  return empty(405)
}
