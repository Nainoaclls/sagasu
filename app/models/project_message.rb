# A message in the project conversation: plain text between the buyer who owns the project and the
# approvers it was submitted to (same audience as ProjectPolicy#show?). No bots here.
class ProjectMessage < ApplicationRecord
  belongs_to :project
  belongs_to :user

  validates :body, presence: true, length: { maximum: 2000 }

  scope :chronological, -> { order(:created_at, :id) }

  # Live: every new message is appended to the conversation of everyone viewing it.
  after_create_commit -> { broadcast_append_to [project, :project_messages], target: "conversation_feed" }
end
