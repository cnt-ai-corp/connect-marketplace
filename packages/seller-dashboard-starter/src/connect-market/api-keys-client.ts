import { sellerClient } from '@spree/seller-dashboard'

type RequestFn = <T>(
  method: string,
  path: string,
  options?: { body?: unknown; params?: Record<string, unknown> },
) => Promise<T>

// The seller SDK keeps `request` private; it still carries auth, the seller header and token refresh.
function request<T>(method: string, path: string, options?: { body?: unknown }) {
  return (sellerClient() as unknown as { request: RequestFn }).request<T>(method, path, options)
}

export interface SellerApiKey {
  id: string
  name: string
  token_prefix: string
  scopes: string[]
  created_by: string | null
  created_at: string
  last_used_at: string | null
  expires_at: string | null
  revoked_at: string | null
  status: 'active' | 'expired' | 'revoked'
}
// The scopes endpoint names each permission and nothing more.
export interface SellerApiKeyScope {
  key: string
}

export const sellerApiKeysClient = {
  list: () => request<{ data: SellerApiKey[] }>('GET', '/connect/api_keys'),
  scopes: () => request<{ data: SellerApiKeyScope[] }>('GET', '/connect/api_key_scopes'),
  create: (body: { name: string; scopes: string[]; expires_at?: string }) =>
    request<{ data: SellerApiKey; token: string }>('POST', '/connect/api_keys', { body }),
  revoke: (id: string) => request<void>('DELETE', `/connect/api_keys/${encodeURIComponent(id)}`),
}
