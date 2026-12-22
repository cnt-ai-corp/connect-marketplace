require 'rails_helper'

# Checkout asks a buyer with a synthetic (no-mail) address for a phone number,
# and for an email when the cart holds a digital product.
RSpec.describe 'Checkout contact requirements for accounts without mail' do
  let!(:store) { create(:store, default: true) }
  let(:digital_variant) { create(:digital_product, store: store).default_variant }
  let(:physical_variant) { create(:product, store: store).default_variant }

  def requirements_for(cart)
    Spree::Checkout::Requirements.new(cart).call.select { |requirement| requirement[:step] == 'address' }
  end

  def cart_with(email:, phone: '+79990001122', variant: physical_variant)
    cart = create(:cart, store: store, email: email)
    create(:line_item, order: cart, variant: variant)
    cart.update!(ship_address: create(:address, phone: phone))
    cart.reload
  end

  def missing(cart, field)
    requirements_for(cart).any? { |requirement| requirement[:field] == field }
  end

  it 'asks for a phone when the email is synthetic and the address has none' do
    expect(missing(cart_with(email: '42@no-email.id.cnt.me', phone: nil), 'phone')).to be(true)
    expect(missing(cart_with(email: '79161234567@cnt.me', phone: nil), 'phone')).to be(true)
  end

  it 'accepts a cart with a phone on a synthetic email' do
    expect(missing(cart_with(email: '42@no-email.id.cnt.me'), 'phone')).to be(false)
  end

  it 'does not ask for a phone when the buyer has a real email' do
    expect(missing(cart_with(email: 'ada@cnt.test', phone: nil), 'phone')).to be(false)
  end

  it 'asks for an email for a digital product on a synthetic address' do
    expect(missing(cart_with(email: '42@no-email.id.cnt.me', variant: digital_variant), 'email')).to be(true)
  end

  it 'does not ask for an email for a digital product with a real address' do
    expect(missing(cart_with(email: 'ada@cnt.test', variant: digital_variant), 'email')).to be(false)
  end

  it 'does not ask for an email for a physical product on a synthetic address' do
    expect(missing(cart_with(email: '42@no-email.id.cnt.me'), 'email')).to be(false)
  end
end
