# A certificate a supplier holds (ISO 9001, a JIS mark, CE…): who issued it and until when it is valid. Its state
# is computed from the dates, never stored: valid, expiring within EXPIRING_WITHIN, expired, or open-ended.
class Homologation < ApplicationRecord
  EXPIRING_WITHIN = 30.days

  belongs_to :supplier
  belongs_to :user, optional: true

  validates :certificate, presence: true, length: { maximum: 120 }
  validates :issuer, :number, length: { maximum: 120 }
  validates :scope, length: { maximum: 1000 }
  validate :dates_in_order

  normalizes :certificate, :issuer, :number, with: ->(value) { value.to_s.squish.presence }

  scope :by_expiry, -> { order(Arel.sql("expires_on IS NULL, expires_on"), :certificate) }
  scope :current, -> { where(expires_on: nil).or(where(expires_on: Date.current..)) }
  scope :expired, -> { where(expires_on: ...Date.current) }
  scope :expiring, -> { where(expires_on: Date.current..(Date.current + EXPIRING_WITHIN)) }

  # :expired, :expiring, :valid or :open (no expiry date given)
  def state(on: Date.current)
    return :open if expires_on.nil?
    return :expired if expires_on < on
    return :expiring if expires_on <= on + EXPIRING_WITHIN

    :valid
  end

  def current?(on: Date.current)
    state(on: on) != :expired
  end

  private

  def dates_in_order
    return unless issued_on && expires_on && expires_on < issued_on

    errors.add(:expires_on, :before_issue)
  end
end
