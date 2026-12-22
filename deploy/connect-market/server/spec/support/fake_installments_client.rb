# In-memory installment gateway for specs. Specs set it as the adapter and
# decide how the gateway answers: its state, its outcomes and its outages.
class FakeInstallmentsClient < ConnectMarket::Installments::Client
  Operation = ConnectMarket::Installments::Client::Operation
  Event = ConnectMarket::Installments::Client::Event

  attr_accessor :cancel_result, :fulfill_result
  attr_reader :calls

  def initialize
    @operations = {}
    @calls = []
    @unavailable = false
    @cancel_result = :canceled
    @fulfill_result = :accepted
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
    id = "fake-#{SecureRandom.hex(8)}"
    @operations[id] = Operation.new(
      id:, state: 'open', url: "https://gateway.test/#{id}", expires_at: request[:expires_in].seconds.from_now,
      amount_minor: request[:amount_minor], currency: request[:currency], cancelable: true, reason: nil
    )
  end

  def fetch(operation_id)
    guard!
    @calls << [:fetch, operation_id]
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
