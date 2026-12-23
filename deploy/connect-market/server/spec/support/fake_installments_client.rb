# In-memory installment gateway for specs. Specs set it as the adapter and
# decide how the gateway answers: its state, its outcomes and its outages.
class FakeInstallmentsClient < ConnectMarket::Installments::Client
  Operation = ConnectMarket::Installments::Client::Operation
  Event = ConnectMarket::Installments::Client::Event

  DEFAULT_PROGRAMS = [
    { program: 'bnpl', title: 'Рассрочка без наценки', subtitle: '3 платежа',
      example: { plan_title: '3 месяца', down_payment: 0, markup: 0, total_amount: 4800000, schedule: [] } }
  ].freeze

  attr_accessor :cancel_result, :fulfill_result, :return_result, :programs_result, :create_refusal, :calculator_result
  attr_reader :calls, :program_calls, :calculator_calls

  def initialize
    @operations = {}
    @calls = []
    @program_calls = []
    @calculator_calls = []
    @summaries = {}
    @unavailable = false
    @cancel_result = :canceled
    @fulfill_result = :accepted
    @return_result = :returning
    @programs_result = DEFAULT_PROGRAMS
    @calculator_result = { valid_until: 5.minutes.from_now, options: [] }
    @create_refusal = nil
  end

  def calculator(request)
    guard!
    @calculator_calls << request
    calculator_result
  end

  # Sets what summary answers for an operation.
  def set_summary(operation_id, summary)
    @summaries[operation_id] = summary
  end

  def programs(request)
    guard!
    @program_calls << request
    programs_result
  end

  def summary(operation_id)
    guard!
    @summaries[operation_id]
  end

  # Changes an operation that create has already made.
  def set(operation_id, state:, **attributes)
    @operations[operation_id] = @operations.fetch(operation_id).with(state:, **attributes)
  end

  def unavailable!
    @unavailable = true
  end

  def create(request, idempotency_key:)
    guard!
    @calls << [:create, request, idempotency_key]
    raise create_refusal if create_refusal

    id = "fake-#{SecureRandom.hex(8)}"
    @operations[id] = Operation.new(
      id:, state: 'open', url: "https://gateway.test/#{id}", expires_at: request[:expires_in].seconds.from_now,
      amount_minor: request[:amount_minor], currency: request[:currency], cancelable: true, reason: nil
    )
  end

  # Makes every read refuse for good, as after a revoked key.
  def refuse_fetch!(refused = true)
    @refuse_fetch = refused
  end

  def fetch(operation_id)
    guard!
    @calls << [:fetch, operation_id]
    raise Refused, 'installments gateway refused (401 unauthorized)' if @refuse_fetch

    @operations.fetch(operation_id)
  end

  def cancel(operation_id, idempotency_key:)
    guard!
    @calls << [:cancel, operation_id, idempotency_key]
    cancel_result
  end

  def fulfill(operation_id, idempotency_key:)
    guard!
    @calls << [:fulfill, operation_id, idempotency_key]
    fulfill_result
  end

  def return_goods(operation_id, idempotency_key:)
    guard!
    @calls << [:return_goods, operation_id, idempotency_key]
    return_result
  end

  def verify_event(raw_body, headers)
    raise SignatureError, 'bad signature' unless headers['X-Test-Signature'] == 'valid'

    payload = JSON.parse(raw_body)
    Event.new(id: payload.fetch('id'), operation_id: payload.fetch('operation_id'),
              occurred_at: Time.zone.parse(payload.fetch('occurred_at')))
  end

  private

  def guard!
    raise Unavailable, 'gateway is down' if @unavailable
  end
end
