Spree.hooks.register('products.propose.after_propose', 'ConnectMarket::SellerSites::PublishOnSite')

Rails.application.config.to_prepare do
  unless Spree::Products::Propose.ancestors.include?(ConnectMarket::SellerSites::SiteApproval)
    Spree::Products::Propose.prepend(ConnectMarket::SellerSites::SiteApproval)
  end
end
