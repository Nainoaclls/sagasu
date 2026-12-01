# One row per (approval, supplier) once the buyer has marked the RFQ invitation as sent.
# The invitation text itself is never stored: it is rebuilt from the approval's frozen
# snapshot (see RfqInvitationBuilder). Nothing is emailed without the buyer's click (RfqInvitationMailer).
class RfqInvitation < ApplicationRecord
  belongs_to :approval
  belongs_to :supplier
  belongs_to :user, optional: true

  validates :supplier_id, uniqueness: { scope: :approval_id }

  # The key of the supplier's private reply page (24 random characters, unique index). Rows created before
  # the reply link existed get theirs the first time it is needed (reply_token!).
  has_secure_token :reply_token

  scope :sent, -> { where.not(sent_at: nil) }

  def sent?
    sent_at.present?
  end

  def declined?
    declined_at.present?
  end

  def reminded?
    reminded_at.present?
  end

  # The buyer confirms they contacted the supplier; a second click is a no-op.
  def mark_sent!(by:)
    update!(sent_at: sent_at || Time.current, user: user || by)
  end

  # The supplier said no (or the buyer drops them); reopening takes it back
  def decline!(by:)
    update!(declined_at: declined_at || Time.current, user: user || by)
  end

  def reopen!
    update!(declined_at: nil)
  end

  # A reminder went out: each one moves the date, the history stays in the buyer's mailbox
  def remind!(by:)
    update!(reminded_at: Time.current, user: user || by)
  end

  def opened?
    opened_at.present?
  end

  # The supplier opened their link: only the first time is kept (a plain column write, nothing else moves)
  def opened!
    update_column(:opened_at, Time.current) unless opened?
  end

  def reply_token!
    regenerate_reply_token if reply_token.blank?
    reply_token
  end

  # The supplier can still answer until every group they were asked about is awarded (to them or to someone
  # else), or the order is placed. Nothing more is said to them about why a request is closed (they must not
  # learn who won).
  def accepting_replies?
    approval.approved? && !approval.project.closed? && !fully_awarded?
  end

  def fully_awarded?
    mine = approval.group_indexes_for(supplier_id)
    awarded = approval.offers.where(awarded: true).flat_map(&:awarded_scope)
    mine.any? && mine.all? { |index| awarded.include?(index) }
  end

  # The supplier answered from their link: they obviously got the invitation, and a "no" is taken back
  def reply_received!
    update!(sent_at: sent_at || Time.current, declined_at: nil)
  end

  # The supplier said no from their link
  def declined_by_supplier!
    update!(sent_at: sent_at || Time.current, declined_at: declined_at || Time.current)
  end
end
