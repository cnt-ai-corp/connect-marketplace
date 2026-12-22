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
      ConnectMarket::SellerTools::ListCatalogOptions ConnectMarket::SellerTools::UpdateVariant
      ConnectMarket::SellerTools::CreatePhotoUpload ConnectMarket::SellerTools::AddPhoto
      ConnectMarket::SellerTools::RemovePhoto
      ConnectMarket::SellerTools::GetSite ConnectMarket::SellerTools::UpdateSite
      ConnectMarket::SellerTools::SaveSection ConnectMarket::SellerTools::PlaceProduct
    ],
    audience: :seller
  )
end
