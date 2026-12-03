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

  # "@Ken" or "@Ken Tanaka": a person of the conversation named by first name or full name. Only a Latin letter or
  # digit right after the name stops it ("@Kenji" is not Ken), so "@田中さん" still names 田中.
  def self.mention_pattern(names)
    alternatives = names.uniq.sort_by { |name| -name.length }.map { |name| Regexp.escape(name) }
    /(?<![\w@])@(?:#{alternatives.join('|')})(?![A-Za-z0-9_])/i
  end

  def self.names_of(person)
    [person.name, person.first_name]
  end

  # The people of the conversation this message names (never its author)
  def mentioned_users(people = project.conversation_participants.to_a)
    return [] if bot?

    people.reject { |person| person == user }
          .select { |person| body.match?(self.class.mention_pattern(self.class.names_of(person))) }
  end

  private

  # The others hear about a person's message, and those it names are told directly; Sagasu's answer goes to
  # whoever asked (they may have left)
  def notify_participants
    if bot?
      asker = ai_run&.user
      Notification.notify_message!(user: asker, project: project, actor: nil) if asker
    else
      people = project.conversation_participants.to_a
      mentioned = mentioned_users(people)
      mentioned.each { |person| Notification.notify!(user: person, project: project, kind: :mention, actor: user) }
      (people - mentioned).each do |participant|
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
