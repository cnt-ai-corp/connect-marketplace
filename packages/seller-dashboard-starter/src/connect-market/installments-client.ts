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

export const installmentsClient = {
  get: () => request<{ data: InstallmentsState }>('GET', '/connect/installments'),
  setEnabled: (enabled: boolean) =>
    request<{ data: InstallmentsState }>('PATCH', '/connect/installments', { body: { enabled } }),
  connect: () =>
    request<{ data: { authorize_url: string } }>('POST', '/connect/installments/connection'),
  disconnect: () => request<void>('DELETE', '/connect/installments/connection'),
}
