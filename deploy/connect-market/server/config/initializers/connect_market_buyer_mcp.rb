module ConnectMarket
  mattr_accessor :buyer_agent_tools
end

Rails.application.config.to_prepare do
  ConnectMarket.buyer_agent_tools = Spree::AgentTools::Registry.new(
    %w[
      ConnectMarket::BuyerTools::SearchProducts ConnectMarket::BuyerTools::GetProduct
      ConnectMarket::BuyerTools::ListCategories ConnectMarket::BuyerTools::GetCart
      ConnectMarket::BuyerTools::AddToCart ConnectMarket::BuyerTools::UpdateCartItem
      ConnectMarket::BuyerTools::RemoveCartItem ConnectMarket::BuyerTools::SetDelivery
      ConnectMarket::BuyerTools::CheckoutLink ConnectMarket::BuyerTools::ListOrders
      ConnectMarket::BuyerTools::GetOrder ConnectMarket::BuyerTools::ListAddresses
    ],
    audience: :store
  )
end
