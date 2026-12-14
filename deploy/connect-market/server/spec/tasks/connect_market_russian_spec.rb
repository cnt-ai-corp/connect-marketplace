require 'rails_helper'

RSpec.describe ConnectMarket::RussianStoreData do
  let!(:store) { create(:store, default: true, default_locale: 'ru') }
  let(:other_store) { create(:store) }
  let(:service) { described_class.new(store) }

  after { I18n.backend.reload! }

  # The base column, bypassing the translation layer that policies use.
  def raw_name(record)
    record.class.unscoped.where(id: record.id).pick(record.class.arel_table[:name])
  end

  it 'gives English rows their Russian names, and a second run changes nothing' do
    channel = create(:channel, store: store, name: 'Online Store')
    reason = create(:return_reason, store: store, name: 'Damaged/Defective')

    changes = service.apply

    expect(channel.reload.name).to eq('Интернет-магазин')
    expect(reason.reload.name).to eq('Повреждён или с браком')
    expect(changes).to include(
      hash_including(model: 'channel', id: channel.prefixed_id, column: 'name', from: 'Online Store', to: 'Интернет-магазин')
    )
    expect(service.apply).to eq([])
  end

  it 'keeps a name the merchant changed' do
    channel = create(:channel, store: store, name: 'Our Shop')

    service.apply

    expect(channel.reload.name).to eq('Our Shop')
  end

  it 'renames a policy without changing its slug' do
    policy = create(:policy, owner: store, name: 'Terms of Service')
    Spree::Policy.unscoped.where(id: policy.id).update_all(name: 'Terms of Service')
    slug = Spree::Policy.unscoped.find(policy.id).slug

    service.apply

    expect(raw_name(policy)).to eq('Условия использования')
    expect(Spree::Policy.unscoped.find(policy.id).slug).to eq(slug)
  end

  it 'leaves another store alone' do
    other = create(:channel, store: other_store, name: 'Online Store')
    create(:channel, store: store, name: 'Online Store')

    service.apply

    expect(other.reload.name).to eq('Online Store')
  end

  it 'changes nothing on a dry run, and revert restores the English names' do
    channel = create(:channel, store: store, name: 'Online Store')

    dry = service.apply(dry_run: true)

    expect(dry).not_to be_empty
    expect(channel.reload.name).to eq('Online Store')

    changes = service.apply
    expect(channel.reload.name).to eq('Интернет-магазин')

    service.revert(changes)
    expect(channel.reload.name).to eq('Online Store')
  end

  it 'does not revert a row changed since the rename' do
    kept = create(:channel, store: store, name: 'Online Store')
    edited = create(:channel, store: store, name: 'Wholesale')
    changes = service.apply

    edited.update_column(:name, 'Мой опт')
    service.revert(changes)

    expect(kept.reload.name).to eq('Online Store')
    expect(edited.reload.name).to eq('Мой опт')
    expect(service.skipped).to include(hash_including(id: edited.prefixed_id, reason: 'the row changed after the rename'))
  end

  it 'renames only seeded saved reports' do
    I18n.backend.store_translations(
      :ru,
      spree: {
        reporting: {
          seeds: {
            failed_payments: {
              name: 'Неудачные платежи',
              description: 'Платежи, которые не прошли за последние четыре недели.'
            }
          }
        }
      }
    )
    report = create(:saved_report, store: store, name: 'Failed payments', seeded: false)
    seeded = create(:saved_report, store: store, name: 'Failed payments 2', seeded: true)

    service.apply

    expect(report.reload.name).to eq('Failed payments')
    expect(seeded.reload.name).to eq('Failed payments 2')
  end

  it 'skips a row whose Russian name is already used in the store' do
    english = create(:return_reason, store: store, name: 'Damaged/Defective')
    create(:return_reason, store: store, name: 'Повреждён или с браком')

    service.apply

    expect(english.reload.name).to eq('Damaged/Defective')
    expect(service.skipped).to include(hash_including(id: english.prefixed_id))
  end

  it 'changes nothing when the default language is not ru' do
    allow(store).to receive(:default_locale).and_return('en')
    channel = create(:channel, store: store, name: 'Online Store')

    expect { service.apply }.to raise_error(ConnectMarket::RussianStoreData::WrongLocale)
    expect(channel.reload.name).to eq('Online Store')
  end

  it 'refuses a revert list that names a model outside the map' do
    expect do
      service.revert([{ model: 'order', id: 'ord_1', column: 'name', from: 'a', to: 'b' }])
    end.to raise_error(ArgumentError, 'Unknown model in a change')
  end

  describe 'rake tasks' do
    before do
      Rails.application.load_tasks unless Rake::Task.task_defined?('connect_market:russian_data')
    end

    def run_task(name, env = {})
      allow(ENV).to receive(:[]).and_call_original
      env.each { |key, value| allow(ENV).to receive(:[]).with(key).and_return(value) }
      Rake::Task[name].reenable
      original = $stdout
      $stdout = StringIO.new
      Rake::Task[name].invoke
      $stdout.string
    ensure
      $stdout = original
    end

    it 'prints one line per change and a REVERT line that undoes it' do
      channel = create(:channel, store: store, name: 'Online Store')

      output = run_task('connect_market:russian_data')
      revert_line = output.lines.find { |line| line.start_with?('REVERT ') }

      expect(channel.reload.name).to eq('Интернет-магазин')
      expect(output).to include("channel #{channel.prefixed_id} name: Online Store → Интернет-магазин")

      run_task('connect_market:russian_data_revert', 'CHANGES' => revert_line.delete_prefix('REVERT ').strip)
      expect(channel.reload.name).to eq('Online Store')
    end

    it 'writes nothing and prints no REVERT line with DRY_RUN=1' do
      channel = create(:channel, store: store, name: 'Online Store')

      output = run_task('connect_market:russian_data', 'DRY_RUN' => '1')

      expect(output).not_to include('REVERT ')
      expect(output).to include('DRY_RUN:')
      expect(channel.reload.name).to eq('Online Store')
    end

    it 'stops with a message when the default language is not ru' do
      allow(Spree::Store).to receive(:default).and_return(store)
      allow(store).to receive(:default_locale).and_return('en')

      expect { run_task('connect_market:russian_data') }.to raise_error(SystemExit)
    end
  end
end
