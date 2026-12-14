module ConnectMarket
  # Gives the records a new store starts with their Russian names. A row changes
  # only while its text still equals the English original, so a merchant's own
  # names stay. Rows are written with update_all, not save: a policy's slug is
  # part of its public link and must not be rebuilt from the new name.
  class RussianStoreData
    class WrongLocale < StandardError; end

    TEXT_COLUMNS = %w[name description].freeze
    SAVED_REPORT = 'Spree::SavedReport'.freeze

    # Their names are not unique per store, so two rows may share one.
    NAMES_MAY_REPEAT = %w[Spree::Channel Spree::CommissionRate Spree::Policy].freeze

    NAMES = {
      'Spree::Channel' => {
        'name' => { 'Online Store' => 'Интернет-магазин', 'Wholesale' => 'Опт' }
      },
      'Spree::CustomerGroup' => {
        'name' => { 'Wholesale' => 'Опт' }
      },
      'Spree::DeliveryMethod' => {
        'name' => {
          'Standard' => 'Стандартная доставка',
          'International Shipping' => 'Международная доставка',
          'Store Pickup' => 'Самовывоз',
          'Digital Delivery' => 'Электронная доставка'
        }
      },
      'Spree::DeliveryProfile' => {
        'name' => { 'General' => 'Основной', 'Digital' => 'Цифровые товары' }
      },
      'Spree::DeliveryZone' => {
        'name' => { 'Domestic' => 'По стране', 'International' => 'Другие страны' },
        'description' => { 'Everywhere else' => 'Все остальные страны', 'Russian Federation' => 'Россия' }
      },
      'Spree::PaymentMethod' => {
        'name' => { 'Store Credit' => 'Баланс магазина' },
        'description' => { 'Store Credit' => 'Баланс магазина' }
      },
      'Spree::TaxCategory' => {
        'name' => { 'Default' => 'Основная', 'Non-taxable' => 'Без налога' }
      },
      'Spree::ProductType' => {
        'name' => { 'Default' => 'Обычный товар', 'Digital' => 'Цифровой товар' }
      },
      'Spree::ReturnReason' => {
        'name' => {
          'Accidental order' => 'Заказано по ошибке',
          'Better price available' => 'Нашлась цена ниже',
          'Damaged/Defective' => 'Повреждён или с браком',
          'Different from description' => 'Не соответствует описанию',
          'Different from what was ordered' => 'Прислали не тот товар',
          'Missed estimated delivery date' => 'Не доставлен в срок',
          'Missing parts or accessories' => 'Не хватает деталей или аксессуаров',
          'No longer needed/wanted' => 'Больше не нужен',
          'Unauthorized purchase' => 'Покупка без разрешения владельца'
        }
      },
      'Spree::ClaimReason' => {
        'name' => {
          'Arrived damaged' => 'Пришёл повреждённым',
          'Item not as described' => 'Не соответствует описанию',
          'Missing item from order' => 'В заказе не хватает товара',
          'Never arrived' => 'Не доставлен',
          'Wrong item sent' => 'Прислали не тот товар'
        }
      },
      'Spree::OrderCancellationReason' => {
        'name' => {
          'Customer changed their mind' => 'Покупатель передумал',
          'Duplicate order' => 'Повторный заказ',
          'Order expired' => 'Срок заказа истёк',
          'Out of stock' => 'Нет в наличии',
          'Payment declined' => 'Платёж отклонён',
          'Staff error' => 'Ошибка сотрудника',
          'Suspected fraud' => 'Подозрение на мошенничество'
        }
      },
      'Spree::RefundReason' => {
        'name' => {
          Spree::RefundReason::RETURN_PROCESSING_REASON => 'Обработка возврата',
          Spree::RefundReason::ORDER_CANCELED_REASON => 'Заказ отменён',
          Spree::RefundReason::SHIPMENT_CANCELED_REASON => 'Отправление отменено'
        }
      },
      'Spree::CommissionRate' => {
        'name' => { 'Marketplace default' => 'Комиссия маркетплейса' }
      },
      'Spree::StockLocation' => {
        'name' => { 'Shop location' => 'Основной склад' }
      },
      'Spree::PackageType' => {
        'name' => { 'Shipping box' => 'Коробка для отправки' }
      },
      'Spree::TaxExemptionReason' => {
        'name' => {
          'Agricultural' => 'Сельское хозяйство',
          'Charitable organization' => 'Благотворительная организация',
          'Educational institution' => 'Образовательное учреждение',
          'Government' => 'Государственное учреждение',
          'Manufacturing' => 'Производство',
          'Resale' => 'Перепродажа'
        }
      },
      'Spree::Market' => {
        'name' => { 'Russian Federation' => 'Россия' }
      },
      'Spree::Policy' => {
        'name' => {
          'Terms of Service' => 'Условия использования',
          'Privacy Policy' => 'Политика конфиденциальности',
          'Returns Policy' => 'Условия возврата',
          'Shipping Policy' => 'Условия доставки'
        }
      }
    }.freeze

    attr_reader :store, :skipped

    def initialize(store)
      @store = store
      @skipped = []
    end

    # Returns the changes made. With dry_run: true, the same list comes back
    # but the database is left as it was.
    def apply(dry_run: false)
      guard_locale!
      in_transaction(dry_run) do
        all_names.each do |class_name, columns|
          model = class_name.constantize
          columns.each do |column, pairs|
            pairs.each do |english, russian|
              rows_with(model, column, english).each { |row| rename(model, row, column, english, russian) }
            end
          end
        end
      end
    end

    # Puts back each `from` whose row still reads `to`. Rows changed since the
    # rename are left alone and listed in #skipped.
    def revert(changes)
      guard_locale!
      @skipped = []
      in_transaction(false) do
        changes.each { |change| revert_one(change) }
      end
    end

    private

    def guard_locale!
      return if store.default_locale.to_s == 'ru'

      raise WrongLocale, "The default store language is #{store.default_locale}, not ru. Nothing was changed."
    end

    def in_transaction(dry_run)
      @changes = []
      ActiveRecord::Base.transaction do
        yield
        store.touch if @changes.any?
        raise ActiveRecord::Rollback if dry_run
      end
      @changes
    end

    def all_names
      NAMES.merge(SAVED_REPORT => saved_report_names)
    end

    # Seeded reports are named in the locale files. A key without a Russian
    # text is left out, so its report keeps the English name.
    def saved_report_names
      I18n.t('spree.reporting.seeds', locale: :en).each_key.with_object({ 'name' => {}, 'description' => {} }) do |key, names|
        TEXT_COLUMNS.each do |column|
          russian = russian_text("spree.reporting.seeds.#{key}.#{column}")
          names[column][I18n.t("spree.reporting.seeds.#{key}.#{column}", locale: :en)] = russian if russian
        end
      end
    end

    def russian_text(key)
      I18n.t(key, locale: :ru, fallback: false, raise: true)
    rescue I18n::MissingTranslationData
      nil
    end

    def rows_with(model, column, english)
      relation = scope_for(model)
      relation = relation.where(seeded: true) if model == Spree::SavedReport
      relation.where(model.arel_table[column].eq(english)).to_a
    end

    def rename(model, row, column, english, russian)
      change = { model: model.api_type, id: row.prefixed_id, column: column, from: english, to: russian }
      if !NAMES_MAY_REPEAT.include?(model.name) && taken?(model, row, column, russian)
        @skipped << change.except(:from, :to).merge(reason: 'the Russian name is already used in this store')
        return
      end

      write(model, row.id, column, russian)
      @changes << change
    end

    def revert_one(change)
      change = change.to_h.symbolize_keys
      model = model_for(change[:model])
      column = change[:column].to_s
      raise ArgumentError, 'Unknown model in a change' unless model
      raise ArgumentError, 'Unknown column in a change' unless TEXT_COLUMNS.include?(column)

      row = row_in_store(model, change[:id])
      return skip(change, 'the row is not in this store') unless row

      unless model.unscoped.where(id: row.id).where(model.arel_table[column].eq(change[:to])).exists?
        return skip(change, 'the row changed after the rename')
      end

      write(model, row.id, column, change[:from])
      @changes << change.slice(:model, :id, :column).merge(from: change[:to], to: change[:from])
    end

    def skip(change, reason)
      @skipped << change.slice(:model, :id, :column).merge(reason: reason)
    end

    def row_in_store(model, prefixed_id)
      row = model.unscoped.find_by_prefix_id(prefixed_id.to_s)
      row if row && scope_for(model, deleted: true).exists?(row.id)
    end

    def model_for(api_type)
      class_name = (NAMES.keys + [SAVED_REPORT]).find { |name| name.constantize.api_type == api_type.to_s }
      class_name&.constantize
    end

    # Every row this store owns. Policies belong to the store as owner; delivery
    # methods, stock locations and package types of sellers are not touched.
    def scope_for(model, deleted: false)
      relation = model == Spree::Policy ? model.unscoped.where(owner: store) : model.unscoped.where(store_id: store.id)
      relation = relation.where(seller_id: nil) if model.column_names.include?('seller_id')
      relation = relation.where(deleted_at: nil) if !deleted && model.column_names.include?('deleted_at')
      relation
    end

    # Matches the unique rules of the tables, which compare names without case
    # and count deleted rows too.
    def taken?(model, row, column, value)
      scope_for(model, deleted: true).where.not(id: row.id).where("LOWER(#{column}) = LOWER(?)", value).exists?
    end

    def write(model, id, column, value)
      attributes = { column => value }
      attributes[:updated_at] = Time.current if model.column_names.include?('updated_at')
      model.unscoped.where(id: id).update_all(attributes)
    end
  end
end
