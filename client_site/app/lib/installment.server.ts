import { defineStoreExtension } from '@spree/sdk'
import { CACHE_FRESH_MS, CACHE_RETRY_MS, marketEnv, storeClient } from '~/lib/catalog.server'
import type { InstallmentContact } from '~/lib/installment-form'
import type { Program } from '~/lib/installment-view'
import type { CartItemInput } from '~/lib/json-request.server'
import { createSwrCache } from '~/lib/swr-cache.server'

export const INSTALLMENT_COOKIE = 'installment'
export const INSTALLMENT_COOKIE_PATH = '/installment'
// A down payment may wait up to 10 days, so the purchase cookie lives 14 days.
const INSTALLMENT_COOKIE_MAX_AGE = 1_209_600
// A random token of 32 bytes in urlsafe base64 is 43 characters.
const TOKEN = /^[A-Za-z0-9_-]{20,100}$/

export const PREVIEW_COOKIE = 'installment_preview'
export const PREVIEW_HEADER = 'X-Connect-Installments-Preview'
const PREVIEW_CODE = /^[A-Za-z0-9_-]{20,200}$/
// A down payment may wait up to 10 days, so the preview cookie lives 14 days too.
const PREVIEW_COOKIE_MAX_AGE = 1_209_600

export type InstallmentStatus = 'waiting' | 'finishing' | 'completed' | 'declined' | 'checking'

export interface DownPayment {
  amount: number
  expires_at: string | null
  claimed_at: string | null
  state?: string
}

export interface InstallmentState {
  status: InstallmentStatus
  order_number: string | null
  total: string | null
  currency: string | null
  continue_url?: string | null
  summary?: unknown
  expired?: boolean
  awaiting_customer?: boolean
  qr_url?: string | null
  returned?: boolean
  down_payment?: DownPayment | null
}

export interface InstallmentStart {
  key: string
  items: CartItemInput[]
  contact: InstallmentContact
  program?: Program
  replaces: string[]
}

const PROGRAMS_TIMEOUT_MS = 4_000

// `pending` means the marketplace is still creating the request for this key: the browser asks again.
// `status` is the marketplace's state of the contract; null when an older marketplace does not send it.
// `qr` is true only when the marketplace sent a secure QR address. The address itself never leaves the server here.
export type StartResult =
  | { kind: 'started'; token: string; redirectUrl: string; status: string | null; qr: boolean }
  | { kind: 'pending' }

interface AvailabilityResponse {
  data: { available: boolean }
}

interface StartResponse {
  data?: { token: string; redirect_url: string; status?: string | null; qr_url?: string | null }
}

interface ProgramsResponse {
  data: unknown
}

interface CalculatorResponse {
  data: unknown
}

// What the marketplace sent for the lines; the browser checks each option before it shows one.
export interface Calculator {
  validUntil: string | null
  options: unknown[]
}

interface StatusResponse {
  data: InstallmentState
}

const installmentStore = defineStoreExtension('connectInstallments', ({ request }) => ({
  availability: () => request<AvailabilityResponse>('GET', '/connect/installments/availability'),
  start: (body: unknown) =>
    request<StartResponse | undefined>('POST', '/connect/installments', { body }),
  programs: (body: { items: CartItemInput[] }) =>
    request<ProgramsResponse>('POST', '/connect/installments/programs', { body }),
  calculator: (body: { items: CartItemInput[] }) =>
    request<CalculatorResponse>('POST', '/connect/installments/calculator', { body }),
  status: (token: string) =>
    request<StatusResponse>('GET', `/connect/installments/${encodeURIComponent(token)}`),
}))

function field(error: unknown, name: string): unknown {
  return typeof error === 'object' && error !== null
    ? (error as Record<string, unknown>)[name]
    : undefined
}

// A test buyer's requests carry their code in a header; the marketplace then answers for that buyer only.
function clientFor(previewCode: string | null) {
  const market = marketEnv()
  if (!previewCode) return storeClient(market)
  const withPreview: typeof fetch = (input, init) => {
    const headers = new Headers(init?.headers)
    headers.set(PREVIEW_HEADER, previewCode)
    return fetch(input, { ...init, headers })
  }
  return storeClient(market, withPreview)
}

async function loadAvailability(previewCode: string | null): Promise<boolean> {
  try {
    const response = await clientFor(previewCode)
      .extend(installmentStore)
      .connectInstallments.availability()
    return response.data.available === true
  } catch (error) {
    console.error('Installment availability could not be checked', {
      status: field(error, 'status') ?? 'network',
    })
    return false
  }
}

// Any failure means «no installment here»: the cart then shows no button, and the cache keeps the answer for a while.
const availabilityCache = createSwrCache<boolean>({
  load: () => loadAvailability(null),
  freshMs: CACHE_FRESH_MS,
  retryMs: CACHE_RETRY_MS,
})

// A test buyer never reads or fills the shared cache, so their answer cannot reach other visitors.
export function installmentAvailable(previewCode: string | null = null): Promise<boolean> {
  if (previewCode) return loadAvailability(previewCode)
  return availabilityCache.get()
}

// Throws the marketplace error; the route turns it into an answer for the browser.
export async function startInstallment(
  input: InstallmentStart,
  previewCode: string | null = null,
): Promise<StartResult> {
  const response = await clientFor(previewCode).extend(installmentStore).connectInstallments.start({
    key: input.key,
    items: input.items,
    contact: input.contact,
    program: input.program,
    replaces: input.replaces,
  })
  if (!response?.data) return { kind: 'pending' }
  return {
    kind: 'started',
    token: response.data.token,
    redirectUrl: response.data.redirect_url,
    status: response.data.status ?? null,
    qr: typeof response.data.qr_url === 'string' && isSecureUrl(response.data.qr_url),
  }
}

// The programmes for these lines, as the marketplace sent them: the browser turns them into the view.
// null means the list could not be read now: a network failure, a timeout after 4 seconds, a 429, a 5xx or an answer
// without a list. An empty list means the marketplace has no programmes, or it refused these lines (400–499, not 429).
export async function installmentPrograms(
  items: CartItemInput[],
  previewCode: string | null = null,
): Promise<unknown[] | null> {
  const call = (async (): Promise<unknown[] | null> => {
    const response = await clientFor(previewCode)
      .extend(installmentStore)
      .connectInstallments.programs({ items })
    return Array.isArray(response.data) ? response.data : null
  })().catch((error: unknown) => {
    const status = field(error, 'status')
    console.error('Installment programs could not be loaded', {
      status: status ?? 'network',
    })
    return typeof status === 'number' && status >= 400 && status < 500 && status !== 429 ? [] : null
  })
  let timer: ReturnType<typeof setTimeout> | undefined
  const timeout = new Promise<unknown[] | null>((resolve) => {
    timer = setTimeout(() => resolve(null), PROGRAMS_TIMEOUT_MS)
  })
  try {
    return await Promise.race([call, timeout])
  } finally {
    clearTimeout(timer)
  }
}

// Same rules as installmentPrograms: 4 seconds, and null means the calculator cannot be read now.
const CALCULATOR_TIMEOUT_MS = 4_000

export async function installmentCalculator(
  items: CartItemInput[],
  previewCode: string | null = null,
): Promise<Calculator | null> {
  const call = (async (): Promise<Calculator | null> => {
    const response = await clientFor(previewCode)
      .extend(installmentStore)
      .connectInstallments.calculator({ items })
    const data = response.data as { valid_until?: unknown; options?: unknown } | null
    if (!data || !Array.isArray(data.options)) return null
    return {
      validUntil: typeof data.valid_until === 'string' ? data.valid_until : null,
      options: data.options,
    }
  })().catch((error: unknown) => {
    console.error('Installment calculator could not be loaded', {
      status: field(error, 'status') ?? 'network',
    })
    return null
  })
  let timer: ReturnType<typeof setTimeout> | undefined
  const timeout = new Promise<null>((resolve) => {
    timer = setTimeout(() => resolve(null), CALCULATOR_TIMEOUT_MS)
  })
  try {
    return await Promise.race([call, timeout])
  } finally {
    clearTimeout(timer)
  }
}

// Copies only the fields this site shows; a field the marketplace adds later never reaches the browser.
// qr_url is copied because the result page draws the code from it; it never goes into an address, a log or storage.
function stateFrom(data: InstallmentState): InstallmentState {
  const {
    status,
    order_number,
    total,
    currency,
    continue_url,
    summary,
    expired,
    awaiting_customer,
    qr_url,
    returned,
    down_payment,
  } = data
  return {
    status,
    order_number,
    total,
    currency,
    continue_url,
    summary,
    expired,
    awaiting_customer,
    qr_url,
    returned,
    down_payment: down_payment ? stateOfDownPayment(down_payment) : down_payment,
  }
}

// Copies the down payment's fields only; the state is kept as sent, and the card reads an unknown one as «awaiting».
function stateOfDownPayment(value: DownPayment): DownPayment {
  const { amount, expires_at, claimed_at, state } = value
  return { amount, expires_at, claimed_at, state }
}

// null for an unknown token. Other failures throw.
export async function installmentStatus(
  token: string,
  previewCode: string | null = null,
): Promise<InstallmentState | null> {
  try {
    const response = await clientFor(previewCode)
      .extend(installmentStore)
      .connectInstallments.status(token)
    return response.data ? stateFrom(response.data) : null
  } catch (error) {
    if (field(error, 'status') === 404) return null
    throw error
  }
}

export function isInstallmentToken(value: string): boolean {
  return TOKEN.test(value)
}

function cookieValue(request: Request, name: string): string | null {
  const header = request.headers.get('cookie') ?? ''
  for (const part of header.split(';')) {
    const [key, ...rest] = part.trim().split('=')
    if (key !== name) continue
    return rest.join('=')
  }
  return null
}

// The token lives only in this cookie: never in an address, a page or a JSON body.
export function readInstallmentToken(request: Request): string | null {
  const value = cookieValue(request, INSTALLMENT_COOKIE)
  return value !== null && isInstallmentToken(value) ? value : null
}

export function readPreviewCode(request: Request): string | null {
  const value = cookieValue(request, PREVIEW_COOKIE)
  return value !== null && PREVIEW_CODE.test(value) ? value : null
}

export function isPreviewCode(value: string): boolean {
  return PREVIEW_CODE.test(value)
}

export function installmentCookie(token: string): string {
  return [
    `${INSTALLMENT_COOKIE}=${token}`,
    'HttpOnly',
    'Secure',
    'SameSite=Lax',
    `Path=${INSTALLMENT_COOKIE_PATH}`,
    `Max-Age=${INSTALLMENT_COOKIE_MAX_AGE}`,
  ].join('; ')
}

export function previewCookie(code: string): string {
  return [
    `${PREVIEW_COOKIE}=${code}`,
    'HttpOnly',
    'Secure',
    'SameSite=Lax',
    'Path=/',
    `Max-Age=${PREVIEW_COOKIE_MAX_AGE}`,
  ].join('; ')
}

export function isSecureUrl(value: string): boolean {
  try {
    return new URL(value).protocol === 'https:'
  } catch {
    return false
  }
}
