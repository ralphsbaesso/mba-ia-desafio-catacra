class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :events, foreign_key: :organizer_id, inverse_of: :organizer, dependent: :restrict_with_exception
  has_many :tickets, dependent: :restrict_with_exception

  enum :role, { participant: "participant", organizer: "organizer" }, default: :participant, validate: true

  normalizes :email_address, with: ->(email) { email.strip.downcase }

  validates :name, presence: true, format: { without: /\0/ }
  validates :email_address, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }
  # Only well-formed emails reach the uniqueness query (PostgreSQL rejects null bytes).
  validates :email_address, uniqueness: true, if: -> { email_address.to_s.match?(URI::MailTo::EMAIL_REGEXP) }
  validates :password, length: { minimum: 8 }, allow_nil: true
end
