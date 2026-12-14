# The first admin, seeded from ADMIN_EMAIL, is named "Spree Admin" when
# ADMIN_FIRST_NAME is unset, and the name shows in the dashboard.
ENV['ADMIN_FIRST_NAME'] = 'Connect Market' if ENV['ADMIN_FIRST_NAME'].blank?
