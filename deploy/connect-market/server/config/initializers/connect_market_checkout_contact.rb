# A Connect ID account without a usable email gets an address that receives no
# mail. Checkout then asks for what the shop needs to reach the buyer.
Rails.application.config.after_initialize do
  Spree::Checkout::Registry.add_requirement(
    step: :address,
    field: :phone,
    message: 'Укажите телефон: почты нет, и магазину нужно с вами связаться',
    satisfied: ->(cart) { cart.ship_address&.phone.present? },
    applicable: ->(cart) { ConnectId::SyntheticEmail.synthetic?(cart.email) && cart.ship_address.present? }
  )

  Spree::Checkout::Registry.add_requirement(
    step: :address,
    field: :email,
    message: 'Для цифровых товаров нужна почта: на неё придёт ссылка',
    satisfied: ->(_cart) { false },
    applicable: ->(cart) { ConnectId::SyntheticEmail.synthetic?(cart.email) && cart.line_items.any?(&:digital?) }
  )
end
