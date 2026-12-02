class Review < ApplicationRecord
  # What a buyer can rate besides the overall stars; each one is optional
  CRITERIA = %w[quality delivery communication price].freeze

  belongs_to :user
  belongs_to :supplier
  belongs_to :project, optional: true

  enum :visibility, { organization: "organization", project: "project" },
       default: "organization", validate: true, prefix: :visible_to
  enum :status, { unverified: "unverified", verified: "verified", disputed: "disputed" },
       default: "unverified", validate: true

  validates :rating, inclusion: { in: 1..5 }
  validates :comment, presence: true, length: { maximum: 2000 }
  validates :project, presence: { message: :required_for_project_visibility },
                      if: :visible_to_project?

  scope :recent_first, -> { order(created_at: :desc) }
  # The made-up reviews of the demo set
  scope :demo, -> { where(demo: true) }

  # From the form: { "quality" => "4", "delivery" => "" }. Blank entries and anything that is not a criterion rated
  # 1 to 5 are dropped, so only real ratings are kept.
  def criteria=(value)
    hash = value.respond_to?(:to_unsafe_h) ? value.to_unsafe_h : value.to_h
    super(hash.stringify_keys.slice(*CRITERIA).transform_values { |score| score.to_s.strip }
              .select { |_key, score| score.match?(/\A[1-5]\z/) }.transform_values(&:to_i))
  end

  # The 1-to-5 score given for one criterion, nil when it was not rated
  def criterion(key)
    criteria[key.to_s]
  end

  # Organization-wide reviews, plus project-only reviews from projects the user takes part in.
  scope :visible_to, lambda { |user|
    where(visibility: "organization").or(where(project_id: Project.involving(user).select(:id)))
  }

  # What the AI may read for a given project: AI-usable reviews the requester is entitled to see,
  # restricted to organization-wide ones or those from this same project. The made-up reviews of the demo set are
  # never read: the AI must not reason from opinions nobody holds.
  scope :ai_context_for, lambda { |project|
    where(demo: false).where(ai_usable: true).where(visibility: "organization")
                      .or(where(demo: false, ai_usable: true, project_id: project.id))
  }

  def negative?
    rating <= 2
  end
end
