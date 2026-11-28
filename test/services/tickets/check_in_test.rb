require "test_helper"

class Tickets::CheckInTest < ActiveSupport::TestCase
  setup do
    @event = create_event
    @ticket = create_ticket(event: @event, code: "ABCD2345")
  end

  test "messages are the exact R10 texts" do
    assert_equal({ invalid: "Ingresso inválido para este evento", event_cancelled: "Evento cancelado",
                   not_confirmed: "Ingresso não confirmado", already_used: "Ingresso já utilizado",
                   granted: "Entrada liberada" }, Tickets::CheckIn::MESSAGES)
  end

  test "confirmed ticket is granted once and keeps its status" do
    assert_equal :granted, check_in("ABCD2345")

    @ticket.reload
    assert_equal "confirmed", @ticket.status
    assert_not_nil @ticket.checked_in_at
  end

  test "second check-in of the same code is already used and keeps the first time" do
    check_in("ABCD2345")
    first = @ticket.reload.checked_in_at

    travel 1.minute do
      assert_equal :already_used, check_in("ABCD2345")
    end
    assert_equal first, @ticket.reload.checked_in_at
  end

  test "code is normalized: lowercase and surrounding spaces" do
    assert_equal :granted, check_in("  abcd2345 \n")
    assert_equal :already_used, check_in("abcd2345 ")
  end

  test "unknown code is invalid" do
    assert_equal :invalid, check_in("ZZZZZZZZ")
  end

  test "code of another event is invalid and the ticket is not touched" do
    other = create_ticket(event: create_event, code: "OTHR2345")

    assert_equal :invalid, check_in("OTHR2345")
    assert_nil other.reload.checked_in_at
  end

  test "hostile inputs are invalid without errors" do
    [ nil, "", "   ", 12_345_678, [ "ABCD2345" ], { code: "ABCD2345" }, "ABCD\u00002345", "ABCD2345\u0000",
      "\u0000ABCD2345", "ABCD2345" * 10_000, "\xFF\xFEABCD".dup.force_encoding("UTF-8"), "ABCD 2345", "ABCD234",
      "ABCD23456", "' OR 1=1 --" ].each do |code|
      assert_equal :invalid, check_in(code), "input: #{code.inspect.first(40)}"
    end
    assert_nil @ticket.reload.checked_in_at
  end

  test "tickets that are not confirmed are not confirmed in an active event" do
    %w[pending declined cancelled refunded].each do |status|
      ticket = create_ticket(event: @event, status:)

      assert_equal :not_confirmed, check_in(ticket.code), status
      assert_nil ticket.reload.checked_in_at
    end
  end

  test "cancelled event wins over every ticket situation except an invalid code" do
    used = create_ticket(event: @event, checked_in_at: 1.hour.ago)
    pending = create_ticket(event: @event, status: "pending")
    @event.update_columns(status: "cancelled", cancelled_at: Time.current)

    assert_equal :invalid, check_in("ZZZZZZZZ")
    assert_equal :event_cancelled, check_in("ABCD2345")
    assert_equal :event_cancelled, check_in(used.code)
    assert_equal :event_cancelled, check_in(pending.code)
    assert_nil @ticket.reload.checked_in_at
  end

  test "event cancelled after it was loaded is seen as cancelled" do
    loaded = Event.find(@event.id)
    Event.where(id: @event.id).update_all(status: "cancelled", cancelled_at: Time.current)

    assert_equal :event_cancelled, Tickets::CheckIn.call(event: loaded, code: "ABCD2345")
  end

  test "ticket refunded between the read and the write is not confirmed and not granted" do
    ticket_id = @ticket.id
    with_change_before_update(-> { Ticket.unscoped.where(id: ticket_id).update_all(status: "refunded") }) do
      assert_equal :not_confirmed, check_in("ABCD2345")
    end
    assert_nil @ticket.reload.checked_in_at
  end

  test "event cancelled (confirmed tickets refunded) between the read and the write is event cancelled" do
    event_id = @event.id
    cancel = lambda do
      Event.unscoped.where(id: event_id).update_all(status: "cancelled", cancelled_at: Time.current)
      Ticket.unscoped.where(event_id:, status: "confirmed").update_all(status: "refunded")
    end
    with_change_before_update(cancel) do
      assert_equal :event_cancelled, check_in("ABCD2345")
    end
    assert_nil @ticket.reload.checked_in_at
  end

  test "ticket checked in between the read and the write is already used" do
    ticket_id = @ticket.id
    with_change_before_update(-> { Ticket.unscoped.where(id: ticket_id).update_all(checked_in_at: Time.current) }) do
      assert_equal :already_used, check_in("ABCD2345")
    end
  end

  test "non-ASCII codes are invalid even when upcase would make them valid" do
    create_ticket(event: @event, code: "SSSS2345")

    [ "ſsss2345", "ßss2345", "ssſs2345", "ABCD２３４５", "ＡBCD2345" ].each do |code|
      assert_equal :invalid, check_in(code), code
    end
  end

  test "tickets from the partner API are checked in like storefront ones" do
    partner = create_ticket(event: @event, channel: "partner", user: nil)

    assert_equal :granted, check_in(partner.code)
  end

  private
    def check_in(code)
      Tickets::CheckIn.call(event: @event, code:)
    end

    # Runs +change+ right before the conditional UPDATE is built (the read already happened).
    def with_change_before_update(change, &block)
      change_first = lambda do |*args, **kwargs|
        change.call if kwargs.key?(:checked_in_at)
        super(*args, **kwargs)
      end
      with_stubbed(Ticket, :where, change_first, &block)
    end
end
