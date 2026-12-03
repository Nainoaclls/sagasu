# Something that happened on a project that concerns someone else: a submission waiting for the approver,
# a decision or a withdrawal for the buyer. Shown under the bell; the count updates live (Turbo Stream),
# and an e-mail can follow when SAGASU_MAIL_NOTIFICATIONS=1.
class Notification < ApplicationRecord
  belongs_to :user
  belongs_to :project
  belongs_to :actor, class_name: "User", optional: true

  # message: something new in the project conversation (a person's message, or Sagasu's answer when actor is nil)
  # reminder: the buyer nudges an approver whose decision is awaited
  # delegated: an approver handed their decision to a colleague (the buyer is told)
  # supplier_replied: a supplier sent an offer, or declined, from their reply link (the buyer is told)
  # supplier_followup / decision_reminder / approver_overdue(+_owner): the recurring reminder jobs
  # mention: someone named this user with @ in the project conversation
  # certificate_alert: a supplier on the bidder list has a certificate expired or expiring (CertificateAlertJob)
  enum :kind, { submitted: "submitted", approved: "approved", returned: "returned", withdrawn: "withdrawn",
                message: "message", reminder: "reminder", delegated: "delegated",
                supplier_replied: "supplier_replied", supplier_question: "supplier_question",
                supplier_followup: "supplier_followup", decision_reminder: "decision_reminder",
                approver_overdue: "approver_overdue", approver_overdue_owner: "approver_overdue_owner",
                review_request: "review_request", review_reminder: "review_reminder",
                certificate_alert: "certificate_alert", supplier_deadline: "supplier_deadline",
                mention: "mention" },
       validate: true

  scope :unread, -> { where(read_at: nil) }
  scope :recent_first, -> { order(created_at: :desc) }

  after_commit :broadcast_count, on: %i[create update]
  after_create_commit :deliver_email, if: -> { Rails.configuration.x.mail_notifications && user.email_notifications? }

  # Nobody is notified of what they did themselves.
  def self.notify!(user:, project:, kind:, actor:)
    return if user == actor

    create!(user: user, project: project, kind: kind, actor: actor)
  end

  # Conversation messages come in bursts: one unread notification per person and project, kept up to date
  # with the latest author and moved to the top, instead of one line (and one e-mail) per message.
  def self.notify_message!(user:, project:, actor:)
    return if user == actor

    existing = user.notifications.unread.message.find_by(project: project)
    if existing
      existing.update!(actor: actor, created_at: Time.current)
    else
      create!(user: user, project: project, kind: :message, actor: actor)
    end
  end

  # Recurring reminder jobs run daily and must stay idempotent: one unread notification per user,
  # project and kind, refreshed (new actor, moved to the top) instead of duplicated on every run.
  def self.notify_coalesced!(user:, project:, kind:, actor: nil)
    return if user == actor

    existing = user.notifications.unread.where(kind: kind).find_by(project: project)
    if existing
      existing.update!(actor: actor, created_at: Time.current)
    else
      create!(user: user, project: project, kind: kind, actor: actor)
    end
  end

  # A supplier answered (nobody is the actor). Answers come in bursts too: one unread line per project.
  def self.notify_supplier_reply!(project:)
    notify_coalesced!(user: project.user, project: project, kind: :supplier_replied)
  end

  # Something said in the project conversation, or someone named there with @: it opens the conversation
  def about_conversation?
    message? || mention?
  end

  # What the buyer does about it is on the invitations page: chase a supplier, answer a question
  def about_invitations?
    supplier_followup? || supplier_question? || supplier_deadline?
  end

  # Asked to rate the suppliers of a finished order (review_request), or reminded of it (review_reminder): the
  # rating is done from the order panel, on the invitations page
  def about_reviews?
    review_request? || review_reminder?
  end

  # The notifications text to use: Sagasu's own answer has no author
  def message_key
    message? && actor.nil? ? "message_bot" : kind
  end

  # The number on the bell, pushed to every open page of this user.
  def self.broadcast_count_for(user)
    count = user.notifications.unread.count
    Turbo::StreamsChannel.broadcast_replace_to(
      [user, :notifications],
      target: "notifications_count", partial: "notifications/count", locals: { count: count }
    )
  end

  def read?
    read_at.present?
  end

  def mark_read!
    update!(read_at: Time.current) unless read?
  end

  private

  def broadcast_count
    self.class.broadcast_count_for(user)
  end

  def deliver_email
    NotificationMailer.with(notification: self).notification.deliver_later
  end
end
