import { registerSlot } from '@spree/seller-dashboard'
import { ConnectMarketApiKeysCard } from './api-keys-card'

registerSlot<{ sellerId: string }>('seller.team.after', {
  id: 'connect-market-api-keys',
  component: ConnectMarketApiKeysCard,
  position: 100,
})
