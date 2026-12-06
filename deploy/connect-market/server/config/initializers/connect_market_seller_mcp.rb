module ConnectMarket
  mattr_accessor :seller_agent_tools
end

Rails.application.config.to_prepare do
  ConnectMarket.seller_agent_tools = Spree::AgentTools::Registry.new(
    %w[
      ConnectMarket::SellerTools::ListProducts ConnectMarket::SellerTools::GetProduct
      ConnectMarket::SellerTools::CreateProduct ConnectMarket::SellerTools::UpdateProduct
      ConnectMarket::SellerTools::SetProductStatus ConnectMarket::SellerTools::ListOrders
      ConnectMarket::SellerTools::GetOrder ConnectMarket::SellerTools::FulfillOrder
    ],
    audience: :seller
  )
end
