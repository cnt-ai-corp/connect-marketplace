module ConnectId
  # A phone-only address may find an existing account by email only while that
  # account has never been linked to a Connect ID subject. Otherwise a reused
  # phone number would open someone else's account.
  module PhoneAddressLinking
    private

    def find_linkable_user(claims)
      user = super
      return user unless user && SyntheticEmail.phone_address?(claims['email'])
      return user unless user.identities.exists?(provider: registry_key)

      nil
    end
  end
end
