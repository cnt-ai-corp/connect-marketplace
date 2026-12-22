export const MAX_BODY_BYTES = 20 * 1024
export const MAX_LINES = 50
const MAX_QUANTITY = 99
const MAX_VARIANT_ID_LENGTH = 100

export interface CartItemInput {
  variant_id: string
  quantity: number
}

export function empty(status: number): Response {
  return new Response(null, { status })
}

function mediaType(header: string | null): string {
  return (header ?? '').split(';')[0].trim().toLowerCase()
}

// The browser sends a form post from this site only; anything else gets a refusal response.
export function jsonRefusal(request: Request): Response | null {
  if (request.headers.get('sec-fetch-site') !== 'same-origin') return empty(403)
  if (mediaType(request.headers.get('content-type')) !== 'application/json') return empty(400)
  return null
}

// Reads at most MAX_BODY_BYTES; null when the body is larger.
export async function readBody(request: Request): Promise<string | null> {
  if (!request.body) return ''
  const reader = request.body.getReader()
  const chunks: Uint8Array[] = []
  let size = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    size += value.byteLength
    if (size > MAX_BODY_BYTES) {
      await reader.cancel()
      return null
    }
    chunks.push(value)
  }
  return new TextDecoder().decode(Buffer.concat(chunks))
}

// Parses cart lines from the browser; anything else in an entry is dropped.
export function parseItems(value: unknown): CartItemInput[] | null {
  if (!Array.isArray(value) || value.length < 1 || value.length > MAX_LINES) return null
  const items: CartItemInput[] = []
  for (const entry of value) {
    if (typeof entry !== 'object' || entry === null) return null
    const { variant_id: variantId, quantity } = entry as Record<string, unknown>
    if (typeof variantId !== 'string' || variantId.length === 0) return null
    if (variantId.length > MAX_VARIANT_ID_LENGTH) return null
    if (typeof quantity !== 'number' || !Number.isInteger(quantity)) return null
    if (quantity < 1 || quantity > MAX_QUANTITY) return null
    items.push({ variant_id: variantId, quantity })
  }
  return items
}

export function parseJsonObject(text: string | null): Record<string, unknown> | null {
  if (text === null) return null
  let data: unknown
  try {
    data = JSON.parse(text)
  } catch {
    return null
  }
  if (typeof data !== 'object' || data === null || Array.isArray(data)) return null
  return data as Record<string, unknown>
}
