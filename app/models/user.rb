class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable

  # buyer: runs projects. approver: decides on bidder lists. auditor: reads every submitted project, its history,
  # decisions and conversation, without prices, and acts on nothing. viewer: reads every submitted project and
  # its status, without prices, conversation or traceability, and acts on nothing.
  enum :role, { buyer: "buyer", approver: "approver", auditor: "auditor", viewer: "viewer" },
       default: "buyer", validate: true

  # What anyone can pick when signing up. The read-only roles open every project to read: they are given by
  # someone who runs the app (bin/rails sagasu:role), never chosen on the form.
  SELF_SERVICE_ROLES = %w[buyer approver].freeze

  def read_only?
    auditor? || viewer?
  end

  has_many :projects, dependent: :destroy
  has_many :approval_circuits, dependent: :destroy
  has_many :reviews, dependent: :destroy
  has_many :ai_runs, dependent: :destroy
  has_many :notifications, dependent: :destroy
  has_many :acted_notifications, class_name: "Notification", foreign_key: :actor_id, inverse_of: :actor,
                                 dependent: :nullify
  has_many :approvals_to_decide, class_name: "Approval", foreign_key: :approver_id,
                                 inverse_of: :approver, dependent: :restrict_with_error
  has_many :approval_steps, foreign_key: :approver_id, inverse_of: :approver, dependent: :restrict_with_error

  # An approver who is away names a colleague: the decisions that come to them meanwhile go to that colleague
  belongs_to :stand_in, class_name: "User", optional: true
  has_many :stood_in_for, class_name: "User", foreign_key: :stand_in_id, inverse_of: :stand_in, dependent: :nullify

  validates :name, presence: true, length: { maximum: 80 }
  validate :absence_is_complete
  # The language chosen for the screens and the e-mails; blank means "follow the device" (cookie, then English)
  validates :locale, inclusion: { in: ->(_user) { I18n.available_locales.map(&:to_s) } }, allow_blank: true
  normalizes :locale, with: ->(value) { value.to_s.strip.presence }

  # The language to write this person's e-mails in
  def mail_locale
    locale.presence || I18n.default_locale.to_s
  end

  def first_name
    name.split.first
  end

  def initials
    name.split.first(2).map { |part| part[0] }.join.upcase
  end

  # The submissions waiting for this approver's own decision right now (their pending step).
  def pending_approvals_count
    approver? ? approval_steps.pending.count : 0
  end

  # Away until (and including) away_until
  def away?(on: Date.current)
    away_until.present? && away_until >= on
  end

  # The colleague who takes this approver's decisions right now: only while away, and only an approver who is
  # not away too (no chain of stand-ins)
  def acting_stand_in
    stand_in if away? && stand_in&.approver? && !stand_in.away?
  end

  # Going away with decisions already waiting: they go to the stand-in now
  def hand_over_pending_steps!
    return unless acting_stand_in

    approval_steps.pending.includes(:approval).find_each do |step|
      step.approval.with_lock { step.approval.hand_over_if_away!(step.reload) }
    end
  end

  private

  def absence_is_complete
    return if away_until.blank?

    errors.add(:away_until, :in_the_past) if away_until_changed? && away_until < Date.current
    errors.add(:stand_in, :blank) if stand_in.nil?
    errors.add(:stand_in, :not_a_colleague) if stand_in && (stand_in == self || !stand_in.approver?)
  end
end
