# A message in the project conversation: plain text between the buyer who owns the project and the
# approvers it was submitted to (same audience as ProjectPolicy#show?), and Sagasu's answers (bot) to
# whoever asks with @sagasu.
class ProjectMessage < ApplicationRecord
  MENTION = /(?<![\w@])@sagasu\b/i

  belongs_to :project
  belongs_to :user, optional: true # a bot message has no author
  belongs_to :ai_run, optional: true # the run that wrote a bot message

  validates :body, presence: true, length: { maximum: 2000 }
  validates :user, presence: true, unless: :bot?

  scope :chronological, -> { order(:created_at, :id) }

  # Live: every new message is appended to the conversation of everyone viewing it.
  after_create_commit -> { broadcast_append_to [project, :project_messages], target: "conversation_feed" }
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

  # The answer comes from a background job (AI with a local fallback); the run records the call
  def ask_sagasu
    run = project.ai_runs.create!(user: user, kind: :conversation)
    ProjectBotJob.perform_later(run, self, I18n.locale.to_s)
  end
end
