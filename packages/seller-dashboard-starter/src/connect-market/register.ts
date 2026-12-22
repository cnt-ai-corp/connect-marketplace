import { registerSlot } from '@spree/seller-dashboard'
import { ConnectMarketApiKeysCard } from './api-keys-card'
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
