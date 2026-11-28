# One ticket for one event, bought on the storefront or through the partner API.
# Born pending (it already takes a seat) and moved by the simulated gateway to
# confirmed or declined. Every status change is a conditional UPDATE on the
# expected previous status, so a late gateway response never overrides a ticket
# that already left pending (for example after an event cancellation).
#
# The full card number is never stored: only card_last4.
class Ticket < ApplicationRecord
  PUBLIC_ID_FORMAT = /\Atkt_[a-z0-9]{10}\z/
  CODE_FORMAT = /\A[A-Z0-9]{8}\z/
  # No 0, O, 1 or I, so codes can be typed at the door without ambiguity.
  CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789".chars.freeze
  CODE_LENGTH = 8
  MAX_IDENTIFIER_ATTEMPTS = 5
  CHANNELS = %w[storefront partner].freeze
  # R05: pending and confirmed tickets take a seat.
  OCCUPYING_STATUSES = %w[pending confirmed].freeze
  STATUS_LABELS = {
    "pending" => "pendente", "confirmed" => "confirmado", "declined" => "recusado",
    "cancelled" => "cancelado", "refunded" => "estornado"
  }.freeze

  belongs_to :event
  belongs_to :user, optional: true

  enum :status, { pending: "pending", confirmed: "confirmed", declined: "declined", cancelled: "cancelled", refunded: "refunded" },
       default: :pending, validate: true

  scope :occupying, -> { where(status: OCCUPYING_STATUSES) }

  before_validation :assign_identifiers, on: :create

  validates :public_id, presence: true, format: { with: PUBLIC_ID_FORMAT }
  validates :code, presence: true, format: { with: CODE_FORMAT }
  validates :buyer_email, presence: true
  validates :channel, inclusion: { in: CHANNELS }
  validates :price_cents, numericality: { only_integer: true, greater_than: 0 }
  validates :card_last4, format: { with: /\A\d{4}\z/ }

  # The only way to load a ticket by public id. Anything that is not a String in
  # the tkt_ format (other types, a null byte) returns nil without querying the
  # database. Works on relations (Ticket.where(channel: "partner").fetch_by_public_id(id)).
  def self.fetch_by_public_id(public_id)
    return unless public_id.is_a?(String) && public_id.match?(PUBLIC_ID_FORMAT)

    find_by(public_id:)
  end

  # How long a ticket may stay pending before Tickets::DeclineStalePendingJob
  # declines it: five times the slowest gateway delay (180 s with the default
  # scale), scaled by GATEWAY_DELAY_SCALE, never below one minute. Either way it
  # is above the slowest delay plus GatewayResponseJob.max_retry_span (about 59 s
  # with the default scale, 23 s with scale 0).
  def self.stale_pending_after
    [ PaymentGateway::Simulated::SLOW.max * 5 * PaymentGateway::Simulated.delay_scale, 60 ].max.seconds
  end

  # Declines (pending -> declined, conditional UPDATE) every pending ticket
  # created before the grace period: covers a gateway job that ran out of
  # retries or was lost. Returns how many tickets changed.
  def self.decline_stale_pending!(now: Time.current)
    pending.where(created_at: ...(now - stale_pending_after)).find_each.count do |ticket|
      ticket.transition!(from: "pending", to: "declined", reason: "no gateway response")
    end
  end

  # Bulk conditional transition (F07: pending -> cancelled, then confirmed ->
  # refunded, under the event lock): a single UPDATE ... WHERE status = from on
  # +scope+ (a Ticket relation). Returns how many tickets changed and writes one
  # aggregated log line.
  def self.transition_all!(scope, from:, to:, reason:)
    raise ArgumentError, "unknown status: #{from} -> #{to}" unless statuses.key?(from.to_s) && statuses.key?(to.to_s)

    count = scope.where(status: from).update_all(status: to, updated_at: Time.current)
    Rails.logger.info("[ticket] #{count} ticket(s) #{from} -> #{to} (#{reason})")
    count
  end

  def self.generate_public_id
    "tkt_#{SecureRandom.alphanumeric(10).downcase}"
  end

  def self.generate_code
    Array.new(CODE_LENGTH) { CODE_ALPHABET[SecureRandom.random_number(CODE_ALPHABET.size)] }.join
  end

  # Creates a ticket drawing a fresh public_id and code on a unique-index
  # collision, inside a savepoint so the surrounding transaction survives.
  # Gives up (re-raising ActiveRecord::RecordNotUnique) after MAX_IDENTIFIER_ATTEMPTS.
  def self.create_with_unique_identifiers!(attributes)
    attempts = 0
    begin
      attempts += 1
      transaction(requires_new: true) { create!(attributes) }
    rescue ActiveRecord::RecordNotUnique
      retry if attempts < MAX_IDENTIFIER_ATTEMPTS
      raise
    end
  end

  def status_label
    STATUS_LABELS.fetch(status)
  end

  def checked_in?
    checked_in_at.present?
  end

  # Applies the gateway answer: pending -> confirmed (approved) or declined.
  # A ticket that already left pending is left untouched; returns whether it changed.
  def apply_gateway_response!(approved)
    # A late approval for a ticket that left pending (cancelled event, stale
    # sweep) is worth a warning: the buyer was charged for nothing.
    transition!(from: "pending", to: approved ? "confirmed" : "declined",
                reason: "gateway #{approved ? "approved" : "declined"}", ignored_level: approved ? :warn : :info)
  end

  # Conditional transition: UPDATE ... WHERE id = ? AND status = from. The
  # decision comes from the number of rows updated, never from a re-read.
  # Returns whether this call changed the ticket (and then updates it in memory).
  def transition!(from:, to:, reason:, ignored_level: :info)
    now = Time.current
    changed = self.class.where(id:, status: from).update_all(status: to, updated_at: now) == 1
    if changed
      self.status = to
      self.updated_at = now
      clear_attribute_changes(%w[status updated_at])
      Rails.logger.info("[ticket] #{public_id} #{from} -> #{to} (#{reason})")
    else
      Rails.logger.public_send(ignored_level, "[ticket] #{public_id} #{reason} ignored: no longer #{from}")
    end
    changed
  end

  private
    def assign_identifiers
      self.public_id = self.class.generate_public_id if public_id.blank?
      self.code = self.class.generate_code if code.blank?
    end
end
