require "test_helper"

class EventTest < ActiveSupport::TestCase
  def form(**overrides)
    { "name" => "Show", "starts_at" => 30.days.from_now.strftime("%Y-%m-%dT20:00"), "venue" => "Bar do Zé",
      "capacity" => "2", "price" => "100,00" }.merge(overrides.stringify_keys)
  end

  def build(**overrides)
    users(:organizer).events.new.tap { |event| event.form_input = form(**overrides) }
  end

  def create_event(status: "draft", **attrs)
    users(:organizer).events.create!(
      { name: "Show", starts_at: 30.days.from_now, venue: "Bar do Zé", capacity: 2, price_cents: 10_000,
        status:, published_at: (Time.current if status != "draft") }.merge(attrs)
    )
  end

  test "valid form input creates a draft with a public id" do
    event = build
    assert event.save

    assert event.draft?
    assert_match(/\Aevt_[a-z0-9]{10}\z/, event.public_id)
    assert_equal event.public_id, event.to_param
    assert_equal 10_000, event.price_cents
    assert_equal 2, event.capacity
  end

  test "public ids are unique" do
    ids = Array.new(20) { create_event.public_id }

    assert_equal ids.uniq.size, ids.size
    duplicate = users(:organizer).events.new(name: "X", starts_at: 1.day.from_now, venue: "Y", capacity: 1,
                                             price_cents: 1, public_id: ids.first)
    assert_raises(ActiveRecord::RecordNotUnique) { duplicate.save(validate: false) }
  end

  test "user has many events" do
    event = create_event

    assert_includes users(:organizer).events, event
    assert_equal users(:organizer), event.organizer
  end

  test "on_sale contains only published events" do
    draft = create_event
    published = create_event(status: "published")
    cancelled = create_event(status: "cancelled", cancelled_at: Time.current)

    assert_equal [ published ], Event.on_sale.where(id: [ draft, published, cancelled ]).to_a
  end

  test "status predicates and labels" do
    event = create_event

    assert event.draft?
    assert event.editable?
    assert_equal "Rascunho", event.status_label
    event.status = "cancelled"
    assert_not event.editable?
    assert_equal "Cancelado", event.status_label
  end

  { "blank name" => [ { name: "" }, :name ],
    "blank venue" => [ { venue: "" }, :venue ],
    "blank starts_at" => [ { starts_at: "" }, :starts_at ],
    "missing price" => [ { price: nil }, :price ],
    "zero capacity" => [ { capacity: "0" }, :capacity ],
    "negative capacity" => [ { capacity: "-1" }, :capacity ],
    "decimal capacity" => [ { capacity: "1.5" }, :capacity ],
    "blank capacity" => [ { capacity: "" }, :capacity ],
    "text capacity" => [ { capacity: "abc" }, :capacity ],
    "capacity above ceiling" => [ { capacity: "100001" }, :capacity ],
    "capacity beyond integer range" => [ { capacity: "99999999999" }, :capacity ],
    "past starts_at" => [ { starts_at: 1.day.ago.strftime("%Y-%m-%dT%H:%M") }, :starts_at ],
    "invalid date" => [ { starts_at: "2030-02-31T20:00" }, :starts_at ],
    "invalid hour" => [ { starts_at: "2030-01-10T25:00" }, :starts_at ],
    "garbage date" => [ { starts_at: "amanhã" }, :starts_at ],
    "array name" => [ { name: [ "a" ] }, :name ],
    "hash price" => [ { price: { "a" => "1" } }, :price ],
    "null byte in name" => [ { name: "Show\0" }, :name ],
    "null byte in starts_at" => [ { starts_at: "2030-01-10T20:00\0" }, :starts_at ],
    "long name" => [ { name: "a" * 256 }, :name ] }.each do |description, (overrides, field)|
    test "rejects #{description}" do
      event = build(**overrides)

      assert_not event.valid?
      assert event.errors[field].any?, "expected an error on #{field}, got #{event.errors.to_hash}"
    end
  end

  test "starts_at exactly now is rejected" do
    freeze_time do
      event = build
      event.starts_at = Time.current

      assert_not event.valid?
      assert_includes event.errors[:starts_at], "deve ser no futuro"
    end
  end

  test "starts_at is read in the application time zone" do
    event = build(starts_at: "2030-01-10T20:00")

    assert_equal Time.zone.local(2030, 1, 10, 20, 0), event.starts_at
    assert_equal "America/Sao_Paulo", event.starts_at.time_zone.name
  end

  test "ceilings are accepted" do
    assert build(capacity: "100000", price: "1.000.000,00").valid?
  end

  { "100" => 10_000, "100,00" => 10_000, "100.00" => 10_000, "1.234,56" => 123_456, "0,5" => 50,
    " 7,25 " => 725 }.each do |text, cents|
    test "price #{text.inspect} is #{cents} cents" do
      event = build(price: text)

      assert event.valid?, event.errors.full_messages.to_sentence
      assert_equal cents, event.price_cents
    end
  end

  { "0" => "deve ser maior que zero", "0,00" => "deve ser maior que zero", "-5" => "deve ser maior que zero",
    "abc" => "não é válido", "10,999" => "não é válido", "1,234.56" => "não é válido",
    "99999999999" => "deve ser no máximo R$ 1.000.000,00", "1.000.000,01" => "deve ser no máximo R$ 1.000.000,00",
    "1234567890123456" => "não é válido", "0000000000000001,00" => "não é válido",
    "" => "não pode ficar em branco" }.each do |text, message|
    test "price #{text.inspect} is rejected" do
      event = build(price: text)

      assert_not event.valid?
      assert_includes event.errors[:price], message
    end
  end

  test "price is shown back as typed and stored price as 100,00" do
    assert_equal "abc", build(price: "abc").price
    assert_equal "1.234,56", users(:organizer).events.new(price_cents: 123_456).price
  end

  test "form input that is not a hash counts as an empty form" do
    event = users(:organizer).events.new
    event.form_input = "abc"

    assert_not event.valid?
    %i[name starts_at venue capacity price].each { |field| assert event.errors[field].any?, field }
  end

  test "status and organizer are not form fields" do
    event = create_event
    other = User.create!(name: "Outro", email_address: "outro@example.com", password: "segredo123", role: "organizer")

    assert event.update_from_form(form(status: "published", organizer_id: other.id))
    assert event.reload.draft?
    assert_equal users(:organizer), event.organizer
  end

  test "update_from_form edits the event" do
    event = create_event

    assert event.update_from_form(form(name: "Novo", capacity: "3", price: "150,00"))
    event.reload
    assert_equal [ "Novo", 3, 15_000 ], [ event.name, event.capacity, event.price_cents ]
  end

  test "editing an event whose date has passed is rejected" do
    event = create_event
    event.update_columns(starts_at: 1.day.ago)

    assert_not event.update_from_form(form(starts_at: 1.day.ago.strftime("%Y-%m-%dT%H:%M")))
    assert event.errors[:starts_at].any?
  end

  test "a cancelled event cannot be updated" do
    event = create_event(status: "cancelled", cancelled_at: Time.current)

    assert_not event.update(name: "Outro")
    assert_includes event.errors[:base], "Evento cancelado não pode ser editado"
    event.reload
    assert_not event.update_from_form(form(name: "Outro"))
    assert_equal "Show", event.reload.name
  end

  test "a published event can be cancelled by a model write" do
    event = create_event(status: "published")

    assert event.update(status: "cancelled", cancelled_at: Time.current)
  end

  test "publish! turns a draft into a published event" do
    event = create_event

    freeze_time do
      assert event.publish!
      event.reload
      assert event.published?
      assert_equal Time.current, event.published_at
    end
  end

  test "publish! on a published event has no effect" do
    event = create_event(status: "published")

    assert_not event.publish!
    assert_includes event.errors[:base], "Evento já está publicado"
    assert event.reload.published?
  end

  test "publish! on a cancelled event has no effect" do
    event = create_event(status: "cancelled", cancelled_at: Time.current)

    assert_not event.publish!
    assert_includes event.errors[:base], "Evento cancelado não pode ser publicado"
    assert event.reload.cancelled?
  end

  test "publish! with a past start date is rejected" do
    event = create_event
    event.update_columns(starts_at: 1.hour.ago)

    assert_not event.publish!
    assert event.errors[:starts_at].any?
    assert event.draft?
    assert event.reload.draft?
  end

  test "fetch_by_public_id! loads through relations" do
    event = create_event(status: "published")
    draft = create_event

    assert_equal event, Event.fetch_by_public_id!(event.public_id)
    assert_equal event, users(:organizer).events.fetch_by_public_id!(event.public_id)
    assert_equal event, Event.on_sale.fetch_by_public_id!(event.public_id)
    assert_raises(ActiveRecord::RecordNotFound) { Event.on_sale.fetch_by_public_id!(draft.public_id) }
    assert_raises(ActiveRecord::RecordNotFound) { Event.fetch_by_public_id!("evt_aaaaaaaaaa") }
  end

  test "fetch_by_public_id! rejects malformed ids without querying" do
    queries = []
    callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }

    ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
      [ "evt_\0abcdefghi", "1", "EVT_AAAAAAAAAA", nil, 1, [ "evt_aaaaaaaaaa" ], { id: 1 } ].each do |id|
        assert_raises(ActiveRecord::RecordNotFound) { Event.fetch_by_public_id!(id) }
      end
    end
    assert_empty queries
  end

  { %w[draft cancelled] => false, %w[published draft] => false, %w[cancelled published] => false,
    %w[cancelled draft] => false, %w[draft published] => true, %w[published cancelled] => true }.each do |(from, to), allowed|
    test "status update #{from} -> #{to} is #{allowed ? "allowed" : "rejected"}" do
      event = create_event(status: from, cancelled_at: (Time.current if from == "cancelled"))

      assert_equal allowed, event.update(status: to)
      assert_equal (allowed ? to : from), event.reload.status
      assert event.errors[:status].any? unless allowed
    end
  end

  test "events can be created directly in any status" do
    %w[draft published cancelled].each { |status| assert create_event(status:).persisted? }
  end

  test "cancelling contract: one write under the lock works for a published event that already started" do
    event = create_event(status: "published")
    event.update_columns(starts_at: 1.hour.ago)

    cancelled = event.with_lock do
      next false unless event.published?

      event.update(status: "cancelled", cancelled_at: Time.current)
    end

    assert cancelled, event.errors.full_messages.to_sentence
    assert event.reload.cancelled?
    assert_not_nil event.cancelled_at
    assert_not event.update(cancelled_at: Time.current)
  end

  test "upcoming keeps only events that have not started" do
    future = create_event(status: "published", starts_at: Time.zone.local(2030, 1, 10, 20, 0))

    travel_to(Time.zone.local(2030, 1, 10, 19, 59)) { assert_includes Event.on_sale.upcoming, future }
    travel_to(Time.zone.local(2030, 1, 10, 20, 0)) do
      assert_not_includes Event.on_sale.upcoming, future
      assert_includes Event.on_sale, future
    end
  end

  test "database rejects capacity below 1 and price not positive" do
    event = create_event

    [ "capacity = 0", "price_cents = 0", "status = 'archived'" ].each do |assignment|
      assert_raises(ActiveRecord::CheckViolation, assignment) do
        Event.transaction(requires_new: true) { Event.where(id: event.id).update_all(assignment) }
      end
    end
  end
end
