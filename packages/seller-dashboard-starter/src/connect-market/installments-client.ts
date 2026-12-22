import { sellerClient } from '@spree/seller-dashboard'

type RequestFn = <T>(method: string, path: string, options?: { body?: unknown }) => Promise<T>

// The seller SDK keeps `request` private; it still carries auth, the seller header and token refresh.
function request<T>(method: string, path: string, options?: { body?: unknown }) {
  return (sellerClient() as unknown as { request: RequestFn }).request<T>(method, path, options)
}

export type InstallmentStatus = 'none' | 'pending' | 'approved' | 'suspended'

export interface InstallmentCategory {
  name: string
  code: string | null
  allowed: boolean
}

export interface InstallmentsState {
  status: InstallmentStatus
  enabled: boolean
  available: boolean
  connectable: boolean
  categories: InstallmentCategory[]
}

export interface DownPaymentRow {
  id: string
  amount: number
  currency: string
  total: string
  expires_at: string | null
  state: 'awaiting' | 'not_received'
  claimed_at: string | null
  created_at: string | null
  items: { name: string; quantity: number }[]
  url: string | null
}

export const installmentsClient = {
  get: () => request<{ data: InstallmentsState }>('GET', '/connect/installments'),
  downPayments: () =>
    request<{ data: DownPaymentRow[] }>('GET', '/connect/installments/down_payments'),
  setEnabled: (enabled: boolean) =>
    request<{ data: InstallmentsState }>('PATCH', '/connect/installments', { body: { enabled } }),
  connect: () =>
    request<{ data: { authorize_url: string } }>('POST', '/connect/installments/connection'),
  disconnect: () => request<void>('DELETE', '/connect/installments/connection'),
}
