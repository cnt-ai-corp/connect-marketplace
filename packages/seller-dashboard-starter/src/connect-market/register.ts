import { registerSlot, settingsNav } from '@spree/seller-dashboard'
import { ConnectMarketApiKeysCard } from './api-keys-card'
import { ConnectMarketDownPaymentsCard } from './down-payments-card'
import { ConnectMarketInstallmentsCard } from './installments-card'

// The panel has no separate page for instalments yet, so the menu entry of the page that holds the card names it.
settingsNav.update('settings.team', {
  labelKey: 'connect_market.installments.nav_label',
  descriptionKey: 'connect_market.installments.nav_description',
  keywords: ['users', 'staff', 'invite', 'members', 'installments', 'рассрочка', 'api'],
})

registerSlot<{ sellerId: string }>('seller.team.after', {
  id: 'connect-market-api-keys',
  component: ConnectMarketApiKeysCard,
  position: 100,
})

registerSlot<{ sellerId: string }>('seller.team.after', {
  id: 'connect-market-installments',
  component: ConnectMarketInstallmentsCard,
  position: 80,
})

// A first payment waits for the seller's answer, so it stands above everything else. The card is hidden when there are none.
registerSlot<{ sellerId: string }>('seller.team.after', {
  id: 'connect-market-down-payments',
  component: ConnectMarketDownPaymentsCard,
  position: 70,
})
