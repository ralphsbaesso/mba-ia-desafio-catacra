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
    new_status = approved ? "confirmed" : "declined"
    answer = approved ? "approved" : "declined"
    changed = self.class.where(id:, status: "pending").update_all(status: new_status, updated_at: Time.current) == 1
    reload
    if changed
      Rails.logger.info("[ticket] #{public_id} pending -> #{new_status} (gateway #{answer})")
    else
      Rails.logger.info("[ticket] #{public_id} gateway #{answer} ignored: status stays #{status}")
    end
    changed
  end

  private
    def assign_identifiers
      self.public_id = self.class.generate_public_id if public_id.blank?
      self.code = self.class.generate_code if code.blank?
    end
end
