import { registerSlot } from '@spree/seller-dashboard'
import { ConnectMarketApiKeysCard } from './api-keys-card'
import { ConnectMarketDownPaymentsCard } from './down-payments-card'
import { ConnectMarketInstallmentsCard } from './installments-card'

registerSlot<{ sellerId: string }>('seller.team.after', {
  id: 'connect-market-api-keys',
  component: ConnectMarketApiKeysCard,
  position: 100,
})

registerSlot<{ sellerId: string }>('seller.team.after', {
  id: 'connect-market-installments',
  component: ConnectMarketInstallmentsCard,
  position: 110,
})

registerSlot<{ sellerId: string }>('seller.team.after', {
  id: 'connect-market-down-payments',
  component: ConnectMarketDownPaymentsCard,
  position: 90,
})
