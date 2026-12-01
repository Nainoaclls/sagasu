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
  enum :kind, { submitted: "submitted", approved: "approved", returned: "returned", withdrawn: "withdrawn",
                message: "message", reminder: "reminder", delegated: "delegated",
                supplier_replied: "supplier_replied" }, validate: true

  scope :unread, -> { where(read_at: nil) }
  scope :recent_first, -> { order(created_at: :desc) }

  after_commit :broadcast_count, on: %i[create update]
  after_create_commit :deliver_email, if: -> { Rails.configuration.x.mail_notifications }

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

  # A supplier answered (nobody is the actor). Answers come in bursts too: one unread line per project.
  def self.notify_supplier_reply!(project:)
    existing = project.user.notifications.unread.supplier_replied.find_by(project: project)
    if existing
      existing.update!(created_at: Time.current)
    else
      create!(user: project.user, project: project, kind: :supplier_replied, actor: nil)
    end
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
