module ConnectMarket
  # The seller's installment agreement as the seller sees it, and the switch that turns installments on or off.
  # Connecting the shop to the partner happens elsewhere. A missing agreement reads as `none` and is never created here.
  class SellerInstallmentsController < Spree::Api::V3::Seller::BaseController
    scoped_resource :seller_profile

    def show
      render json: { data: serialize }
    end

    def update
      enabled = params[:enabled]
      return refuse(I18n.t('connect_market.errors.seller_installments.enabled_not_boolean', default: 'Поле enabled должно быть true или false.')) unless [true, false].include?(enabled)

      account = Installments::Account.find_by(seller: current_seller)
      return refuse(I18n.t('connect_market.errors.seller_installments.not_approved', default: 'Включить рассрочку можно только после одобрения заявки.')) if enabled && !account&.approved?

      if account && !account.update(enabled: enabled)
        return render_validation_error(account.errors)
      end

      render json: { data: serialize }
    end

    private

    def serialize
      account = Installments::Account.find_by(seller: current_seller)
      connectable = Installments::Client.current.present?

      {
        status: account&.status || 'none',
        enabled: account ? account.enabled : false,
        available: connectable && account.present? && account.usable?,
        connectable: connectable,
        categories: categories
      }
    end

    # A section takes the code of its nearest category that has one, as the storefront's products do.
    def categories
      site = ConnectMarket::SellerSite.for_seller(current_seller)
      return [] unless site

      site.sections.map do |section|
        code = Installments::CategoryCode.joins(:category)
                                         .where(category_id: section.self_and_ancestors.select(:id))
                                         .order('spree_categories.lft DESC')
                                         .pick(:code)

        { name: section.name, code: code, allowed: code.present? }
      end
    end

    def refuse(message)
      render_validation_error(message)
    end
  end
end
