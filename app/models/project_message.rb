# A message in the project conversation: plain text between the buyer who owns the project and the
# approvers it was submitted to (same audience as ProjectPolicy#show?), and Sagasu's answers (bot) to
# whoever asks with @sagasu.
class ProjectMessage < ApplicationRecord
  MENTION = /(?<![\w@])@sagasu\b/i

  belongs_to :project
  belongs_to :user, optional: true # a bot message has no author
  belongs_to :ai_run, optional: true # the run that wrote a bot message
  # A comment about one supplier of the project (shown on its card); nil for the general conversation
  belongs_to :supplier, optional: true

  validates :body, presence: true, length: { maximum: 2000 }
  validates :user, presence: true, unless: :bot?
  validate :supplier_on_project

  scope :chronological, -> { order(:created_at, :id) }
  scope :about, ->(supplier) { where(supplier: supplier) }

  # Live: every new message is appended to the conversation of everyone viewing it.
  after_create_commit -> { broadcast_append_to [project, :project_messages], target: "conversation_feed" }
  after_create_commit :notify_participants
  after_create_commit :ask_sagasu, if: :for_sagasu?

  # Bots never summon the bot: only a person's message with @sagasu in it
  def for_sagasu?
    !bot? && body.to_s.match?(MENTION)
  end

  def author_name
    bot? ? "Sagasu" : user.name
  end

  # The question without the mention
  def question
    body.gsub(MENTION, "").squish
  end

  private

  # Only a supplier that is a candidate of this project's groups can be commented on here
  def supplier_on_project
    return if supplier_id.nil? || project.nil?
    return if project.group_suppliers.exists?(supplier_id: supplier_id)

    errors.add(:supplier, :not_on_project)
  end

  # The others hear about a person's message; Sagasu's answer goes to whoever asked (they may have left)
  def notify_participants
    if bot?
      asker = ai_run&.user
      Notification.notify_message!(user: asker, project: project, actor: nil) if asker
    else
      project.conversation_participants.each do |participant|
        Notification.notify_message!(user: participant, project: project, actor: user)
      end
    end
  end

  # The answer comes from a background job (AI with a local fallback); the run records the call
  def ask_sagasu
    run = project.ai_runs.create!(user: user, kind: :conversation)
    ProjectBotJob.perform_later(run, self, I18n.locale.to_s)
  end
end
