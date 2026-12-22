module ConnectMarket
  module Installments
    # The installment code of a store category. A product sells in
    # installments only when its categories give it exactly one code.
    class CategoryCode < ApplicationRecord
      self.table_name = 'connect_installment_categories'

      CODES = %w[
        electronics appliances furniture home_goods clothing shoes accessories kids sports auto_parts tools
        building_materials books education repair_services
      ].freeze

      belongs_to :category, class_name: 'Spree::Category'

      validates :code, inclusion: { in: CODES }
      validates :category_id, uniqueness: true

      # The single code of the product, or nil when it has none or several.
      def self.for_product(product)
        codes = product.categories.filter_map { |category| nearest_code(category) }.uniq
        codes.first if codes.one?
      end

      # A category without its own code takes its nearest ancestor's.
      def self.nearest_code(category)
        ids = category.self_and_ancestors.reorder(lft: :desc).pluck(:id)
        codes = where(category_id: ids).pluck(:category_id, :code).to_h
        ids.filter_map { |id| codes[id] }.first
      end
      private_class_method :nearest_code
    end
  end
end
