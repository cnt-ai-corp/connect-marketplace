# Upstream writes some API error messages as fixed English strings. They are
# translated where the error is rendered, so codes, statuses, details and the
# code that raised them stay as they are.
#
# `connect_market.api_messages` in the English locale lists the upstream texts
# exactly; a `%{detail}` in one matches the variable part, which is kept as is.
# Any other text passes through unchanged.
module ConnectMarket
  module RussianApiErrors
    DETAIL = '%{detail}'.freeze # rubocop:disable Style/FormatStringToken

    def self.templates
      I18n.t('connect_market.api_messages', locale: :en)
    end

    def self.translate(message, locale)
      return message unless message.is_a?(String) && russian?(locale)

      templates.each do |key, english|
        prefix, suffix = english.split(DETAIL, 2)
        detail = {}
        if suffix
          next unless message.start_with?(prefix) && message.end_with?(suffix)

          detail[:detail] = message[prefix.length...(message.length - suffix.length)]
        else
          next unless message == english
        end

        return I18n.t("connect_market.api_messages.#{key}", locale: locale, default: message, **detail)
      end
      message
    end

    def self.russian?(locale)
      locale.to_s.start_with?('ru')
    end

    protected

    def render_error(message:, **)
      super(message: ConnectMarket::RussianApiErrors.translate(message, current_locale), **)
    end

    # The one error upstream renders without render_error.
    def render_rate_limited(...)
      super
      body = JSON.parse(response.body)
      body['error']['message'] = ConnectMarket::RussianApiErrors.translate(body['error']['message'], current_locale)
      self.response_body = body.to_json
    end

    private

    # "%{model} not found" with the model's Russian name. English and every
    # other language keep the upstream message.
    def generate_not_found_message(exception)
      return super unless ConnectMarket::RussianApiErrors.russian?(current_locale)

      model = exception.model.to_s.safe_constantize
      return I18n.t('connect_market.not_found.unknown_record', locale: current_locale) unless model.respond_to?(:model_name)

      label = if extract_model_name(exception) == 'order' && request.path.include?('/carts')
                I18n.t('connect_market.not_found.cart', locale: current_locale)
              else
                I18n.t("activerecord.models.#{model.model_name.i18n_key}",
                       locale: current_locale, count: 1, default: extract_model_name(exception).humanize)
              end
      key = raw_id_lookup?(exception) ? 'spree.api.record_not_found_raw_id' : 'spree.api.record_not_found'
      I18n.t(key, locale: current_locale, model: label)
    end
  end
end

Rails.application.config.to_prepare do
  controller = Spree::Api::V3::BaseController
  controller.prepend(ConnectMarket::RussianApiErrors) unless controller.ancestors.include?(ConnectMarket::RussianApiErrors)
end
