require "test_helper"

class TicketTest < ActiveSupport::TestCase
  setup do
    @event = create_event(capacity: 10)
  end

  test "new ticket gets a public id, a code and starts pending" do
    ticket = Ticket.create!(event: @event, buyer_email: "a@example.com", channel: "storefront", price_cents: 100,
                            card_last4: "0001")

    assert ticket.pending?
    assert_match(/\Atkt_[a-z0-9]{10}\z/, ticket.public_id)
    assert_match(/\A[A-HJ-NP-Z2-9]{8}\z/, ticket.code)
  end

  test "status enum has predicates, scopes and Portuguese labels" do
    labels = %w[pending confirmed declined cancelled refunded].to_h do |status|
      ticket = create_ticket(event: @event, status:)
      assert ticket.public_send("#{status}?")
      assert_includes Ticket.public_send(status), ticket
      [ status, ticket.status_label ]
    end

    assert_equal({ "pending" => "pendente", "confirmed" => "confirmado", "declined" => "recusado",
                   "cancelled" => "cancelado", "refunded" => "estornado" }, labels)
    assert_equal Ticket::STATUS_LABELS, labels
  end

  test "validations" do
    ticket = Ticket.new(event: @event, buyer_email: "", channel: "fax", price_cents: 0, card_last4: "12a4", code: "abc")

    assert_not ticket.valid?
    assert ticket.errors.of_kind?(:buyer_email, :blank)
    assert ticket.errors.of_kind?(:channel, :inclusion)
    assert ticket.errors.of_kind?(:price_cents, :greater_than)
    assert ticket.errors.of_kind?(:card_last4, :invalid)
    assert ticket.errors.of_kind?(:code, :invalid)
    assert Ticket.new(status: "lost").tap(&:valid?).errors.of_kind?(:status, :inclusion)
  end

  test "code and public id are unique in the database" do
    first = create_ticket(event: @event)
    copy = Ticket.new(event: @event, buyer_email: "b@example.com", channel: "partner", price_cents: 100, card_last4: "0002",
                      code: first.code, public_id: Ticket.generate_public_id)
    assert_raises(ActiveRecord::RecordNotUnique) { copy.save!(validate: false) }

    copy = Ticket.new(event: @event, buyer_email: "b@example.com", channel: "partner", price_cents: 100, card_last4: "0002",
                      public_id: first.public_id, code: "ZZZZ2222")
    assert_raises(ActiveRecord::RecordNotUnique) { copy.save!(validate: false) }
  end

  test "database rejects unknown status and channel" do
    ticket = create_ticket(event: @event)

    assert_raises(ActiveRecord::StatementInvalid) { ticket.update_columns(status: "lost") }
    assert_raises(ActiveRecord::StatementInvalid) { Ticket.where(id: ticket.id).update_all(channel: "fax") }
  end

  test "create_with_unique_identifiers! draws a new code after a collision" do
    taken = create_ticket(event: @event).code
    codes = [ taken, taken, "NEWCODE2" ]

    ticket = with_stubbed(Ticket, :generate_code, -> { codes.shift }) do
      Ticket.create_with_unique_identifiers!(event: @event, buyer_email: "c@example.com", channel: "storefront",
                                             price_cents: 100, card_last4: "0001")
    end

    assert_equal "NEWCODE2", ticket.code
    assert ticket.persisted?
  end

  test "create_with_unique_identifiers! gives up after five collisions" do
    taken = create_ticket(event: @event).code

    with_stubbed(Ticket, :generate_code, -> { taken }) do
      assert_raises(ActiveRecord::RecordNotUnique) do
        Ticket.create_with_unique_identifiers!(event: @event, buyer_email: "c@example.com", channel: "storefront",
                                               price_cents: 100, card_last4: "0001")
      end
    end
    assert_equal 1, @event.tickets.count
  end

  test "checked_in? follows checked_in_at" do
    assert_not create_ticket(event: @event).checked_in?
    assert create_ticket(event: @event, checked_in_at: Time.current).checked_in?
  end

  test "builder accepts the documented attributes" do
    user = create_participant
    ticket = create_ticket(event: @event, status: "pending", price_cents: 4_321, code: "ABCD2345", buyer_email: "x@example.com",
                           channel: "partner", user:, checked_in_at: Time.zone.local(2030, 1, 1))

    assert_equal [ 4_321, "ABCD2345", "x@example.com", "partner", user, "pending" ],
                 [ ticket.price_cents, ticket.code, ticket.buyer_email, ticket.channel, ticket.user, ticket.status ]
    assert ticket.checked_in?
    assert_includes user.tickets, ticket
    assert_includes @event.tickets, ticket
  end

  test "fetch_by_public_id finds by public id and returns nil for anything malformed, without querying" do
    ticket = create_ticket(event: @event)

    assert_equal ticket, Ticket.fetch_by_public_id(ticket.public_id)
    assert_nil Ticket.fetch_by_public_id("tkt_0000000000")
    assert_equal ticket, Ticket.where(event: @event).fetch_by_public_id(ticket.public_id)
    assert_nil Ticket.where(channel: "partner").fetch_by_public_id(ticket.public_id)

    queries = []
    callback = ->(*, payload) { queries << payload[:sql] }
    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      [ nil, 42, [ ticket.public_id ], { id: ticket.public_id }, "#{ticket.public_id}\u0000", "tkt_\u0000", "",
        ticket.public_id.upcase, "x" * 10_000 ].each { |value| assert_nil Ticket.fetch_by_public_id(value), value.inspect.first(30) }
    end
    assert_empty queries
  end

  test "transition! decides by the rows updated and updates the record in memory" do
    ticket = create_ticket(event: @event, status: "pending")
    stale_copy = Ticket.find(ticket.id)

    assert ticket.transition!(from: "pending", to: "confirmed", reason: "test")
    assert ticket.confirmed?
    assert_not ticket.changed?
    assert_not stale_copy.transition!(from: "pending", to: "declined", reason: "test")
    assert ticket.reload.confirmed?
  end
end

class TicketTransitionAllTest < ActiveSupport::TestCase
  setup do
    @event = create_event(capacity: 10)
    @other = create_event(capacity: 10)
  end

  test "moves every ticket of the scope in the expected status with one UPDATE and one log line" do
    pending = Array.new(2) { create_ticket(event: @event, status: "pending") }
    confirmed = create_ticket(event: @event, status: "confirmed")
    elsewhere = create_ticket(event: @other, status: "pending")

    output = StringIO.new
    previous = Rails.logger
    updates = []
    callback = ->(*, payload) { updates << payload[:sql] if payload[:sql].start_with?("UPDATE") }
    count = begin
      Rails.logger = ActiveSupport::Logger.new(output)
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        Ticket.transition_all!(@event.tickets, from: "pending", to: "cancelled", reason: "event cancelled")
      end
    ensure
      Rails.logger = previous
    end

    assert_equal 2, count
    assert_equal 1, updates.size
    assert_equal [ "[ticket] 2 ticket(s) pending -> cancelled (event cancelled)" ], output.string.lines.map(&:strip)
    assert pending.all? { |ticket| ticket.reload.cancelled? }
    assert confirmed.reload.confirmed?
    assert elsewhere.reload.pending?
    assert_equal 1, Ticket.transition_all!(@event.tickets, from: "confirmed", to: "refunded", reason: "event cancelled")
    assert_equal 0, Ticket.transition_all!(@event.tickets, from: "pending", to: "cancelled", reason: "again")
  end

  test "rejects unknown statuses" do
    assert_raises(ArgumentError) { Ticket.transition_all!(@event.tickets, from: "pending", to: "lost", reason: "x") }
  end

  test "the stale-pending sweep has an index on status and created_at" do
    assert_includes ActiveRecord::Base.connection.indexes(:tickets).map(&:columns), %w[status created_at]
  end
end
