# An event created by an organizer. It is born a draft, becomes visible on the
# storefront once published (Event.on_sale) and can later be cancelled (F07).
#
# Form input goes through #form_input= (create) or #update_from_form (edit), which
# accept only the form fields and treat values that are not text as invalid.
# Edits validate in the +:edit+ context, so the start date must still be in the future.
#
# R05 lives here and only here: #seats_occupied, #seats_available and the
# Event.with_seat_counts scope used by listings.
class Event < ApplicationRecord
  PUBLIC_ID_FORMAT = /\Aevt_[a-z0-9]{10}\z/
  FORM_FIELDS = %w[name starts_at venue capacity price].freeze
  MAX_CAPACITY = 100_000
  MAX_PRICE_CENTS = 100_000_000
  CANCELLED_EDIT_MESSAGE = "Evento cancelado não pode ser editado".freeze
  STATUS_LABELS = { "draft" => "Rascunho", "published" => "Publicado", "cancelled" => "Cancelado" }.freeze
  # The only status changes an update may make; creation may use any status.
  STATUS_TRANSITIONS = { "draft" => "published", "published" => "cancelled" }.freeze
  MAX_PRICE_INPUT_LENGTH = 15

  # "100", "100,00", "100.00" (up to two decimals) or "1.234,56" (dot as thousands separator).
  PLAIN_PRICE = /\A-?\d+(?:[.,]\d{1,2})?\z/
  GROUPED_PRICE = /\A-?\d{1,3}(?:\.\d{3})+(?:,\d{1,2})?\z/
  # Value of an HTML datetime-local field, read in the application time zone.
  LOCAL_DATETIME = /\A(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d{1,3})?)?\z/

  belongs_to :organizer, class_name: "User", inverse_of: :events
  has_many :tickets, dependent: :restrict_with_exception

  enum :status, { draft: "draft", published: "published", cancelled: "cancelled" }, default: :draft, validate: true

  scope :on_sale, -> { published }
  scope :upcoming, -> { where(arel_table[:starts_at].gt(Time.current)) }
  # Loads the occupied seat count of each event in the same query (no N+1);
  # #seats_occupied and #seats_available then use it. The relation has a custom
  # SELECT, so it does not compose with .count or .pluck: load it (.to_a, .each)
  # and use .size / .length.
  scope :with_seat_counts, lambda {
    occupied = Ticket.occupying.where(Ticket.arel_table[:event_id].eq(arel_table[:id])).select(Arel.star.count)
    select(arel_table[Arel.star], "(#{occupied.to_sql}) AS seats_occupied_count")
  }

  before_validation :assign_public_id, on: :create

  validates :name, :venue, presence: true, length: { maximum: 255 }
  validates :starts_at, presence: true, unless: :starts_at_unparseable?
  validates :capacity, presence: true
  validates :capacity, numericality: { only_integer: true, greater_than_or_equal_to: 1, less_than_or_equal_to: MAX_CAPACITY },
                       allow_nil: true
  validates :public_id, presence: true, format: { with: PUBLIC_ID_FORMAT }
  validate :price_within_range
  validate :starts_at_must_be_parseable
  validate :starts_at_in_future, on: %i[create edit]
  validate :cancelled_event_is_frozen
  validate :status_transition_allowed
  validate :form_values_are_text
  validate :capacity_covers_occupied_seats

  # The only way to load an event by public id; works on relations
  # (Current.user.events, Event.on_sale). Anything that is not a well-formed id
  # (other types, a null byte, which PostgreSQL rejects) raises
  # ActiveRecord::RecordNotFound without querying the database.
  def self.fetch_by_public_id!(public_id)
    raise ActiveRecord::RecordNotFound unless public_id.is_a?(String) && public_id.match?(PUBLIC_ID_FORMAT)

    find_by!(public_id:)
  end

  # Price in cents from text typed in reais, or nil when the text is not a valid amount.
  def self.parse_price_cents(text)
    return unless text.is_a?(String) && text.length <= MAX_PRICE_INPUT_LENGTH

    normalized = text.strip.delete_prefix("R$").strip
    normalized =
      if normalized.match?(GROUPED_PRICE) then normalized.delete(".").tr(",", ".")
      elsif normalized.match?(PLAIN_PRICE) then normalized.tr(",", ".")
      end
    (BigDecimal(normalized) * 100).to_i if normalized
  end

  # Formats integer cents as "1.234,56" (no currency unit); nil counts as zero.
  def self.format_price(cents)
    ActiveSupport::NumberHelper.number_to_rounded(BigDecimal(cents.to_i) / 100, precision: 2, separator: ",", delimiter: ".")
  end

  def to_param
    public_id
  end

  # Pending plus confirmed tickets (R05). A fresh COUNT unless the event was
  # loaded through Event.with_seat_counts; under the row lock (with_lock reloads
  # the record) it is always a fresh COUNT.
  def seats_occupied
    return self[:seats_occupied_count].to_i if has_attribute?(:seats_occupied_count)
    return 0 if new_record?

    tickets.occupying.count
  end

  # Saved capacity minus occupied seats; zero for a cancelled event (R05). A
  # persisted event uses the capacity stored in the database, so a page rendered
  # after an invalid edit never shows seats based on the typed value.
  def seats_available
    return 0 if cancelled?

    saved_capacity = persisted? ? capacity_in_database : capacity
    [ saved_capacity.to_i - seats_occupied, 0 ].max
  end

  def editable?
    !cancelled?
  end

  def status_label
    STATUS_LABELS.fetch(status)
  end

  # Price in reais for the form: what was typed, or the stored price as "100,00".
  def price
    return @price_input if defined?(@price_input)

    self.class.format_price(price_cents) if price_cents
  end

  def price=(value)
    @price_input = value
    self.price_cents = self.class.parse_price_cents(value)
  end

  def starts_at=(value)
    @starts_at_unparseable = false
    if value.is_a?(String) && value.present?
      parsed = parse_local_datetime(value)
      @starts_at_unparseable = parsed.nil?
      super(parsed)
    else
      super
    end
  end

  # Assigns the form fields from raw request input (params[:event]): only
  # FORM_FIELDS are read, so status and organizer never come from the form.
  # Missing fields count as blank and input that is not a hash counts as empty;
  # values that are not text (arrays, hashes) or that carry a null byte are not
  # assigned and make the record invalid.
  def form_input=(input)
    input = {} unless input.respond_to?(:key?)
    @rejected_fields = []
    FORM_FIELDS.each do |field|
      value = input[field]
      if value.nil? || (value.is_a?(String) && !value.include?("\0"))
        public_send("#{field}=", value)
      else
        @rejected_fields << field
      end
    end
  end

  # Applies a form edit under the event row lock. Returns false (with errors)
  # when the input is invalid, the start date is not in the future or the event
  # is cancelled.
  def update_from_form(input)
    with_lock do
      self.form_input = input
      save(context: :edit)
    end
  end

  # draft -> published, under the event row lock. Returns false with an error
  # on base when the event is not a draft or its start date has passed.
  def publish!
    with_lock do
      errors.clear
      if draft?
        self.status = :published
        self.published_at = Time.current
        next true if save(context: :edit)

        restore_attributes(%w[status published_at])
        false
      else
        errors.add(:base, published? ? "Evento já está publicado" : "Evento cancelado não pode ser publicado")
        false
      end
    end
  end

  private
    def assign_public_id
      self.public_id ||= "evt_#{SecureRandom.alphanumeric(10).downcase}"
    end

    def parse_local_datetime(text)
      match = LOCAL_DATETIME.match(text.strip)
      return unless match

      year, month, day, hour, minute, second = match.captures.map(&:to_i)
      return unless Date.valid_date?(year, month, day) && hour < 24 && minute < 60 && second < 60

      Time.zone.local(year, month, day, hour, minute, second)
    end

    def starts_at_unparseable?
      @starts_at_unparseable == true
    end

    def starts_at_must_be_parseable
      errors.add(:starts_at, :invalid) if starts_at_unparseable?
    end

    def starts_at_in_future
      errors.add(:starts_at, "deve ser no futuro") if starts_at && starts_at <= Time.current
    end

    def price_within_range
      if defined?(@price_input) && @price_input.present? && price_cents.nil?
        errors.add(:price, :invalid)
      elsif price_cents.nil?
        errors.add(:price, :blank)
      elsif price_cents <= 0
        errors.add(:price, "deve ser maior que zero")
      elsif price_cents > MAX_PRICE_CENTS
        errors.add(:price, "deve ser no máximo R$ #{self.class.format_price(MAX_PRICE_CENTS)}")
      end
    end

    def cancelled_event_is_frozen
      errors.add(:base, CANCELLED_EDIT_MESSAGE) if persisted? && status_in_database == "cancelled"
    end

    def status_transition_allowed
      return if new_record? || !status_changed?
      return if STATUS_TRANSITIONS[status_in_database] == status

      from, to = [ status_in_database, status ].map { |value| STATUS_LABELS.fetch(value.to_s, value.to_s) }
      errors.add(:status, "não pode passar de #{from} para #{to}")
    end

    # R03: capacity never drops below the occupied seats. Edits run under the
    # row lock (#update_from_form), so no purchase slips in between.
    def capacity_covers_occupied_seats
      return unless persisted? && capacity_changed? && capacity.is_a?(Integer)

      errors.add(:capacity, "não pode ser menor que as vagas ocupadas") if capacity < seats_occupied
    end

    def form_values_are_text
      @rejected_fields&.each { |field| errors.add(field, :invalid) }
    end
end
