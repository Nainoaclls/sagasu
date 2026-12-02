# Loads what the supplier profile needs: the reviews this user may see, the projects they can attach a
# project-only review to, and the supplier's track record over those projects.
module SupplierReviews
  extend ActiveSupport::Concern

  private

  def load_supplier_reviews(supplier)
    @reviews = policy_scope(supplier.reviews).includes(:user, :project).recent_first
    @review_projects = policy_scope(Project).order(:title)
    @scorecard = SupplierScorecard.new(supplier, projects: policy_scope(Project))
    # The page shows the supplier on a map; also when a review comes back with errors (it renders the same page)
    @map_suppliers = supplier.latitude.present? && supplier.longitude.present? ? [supplier] : []
  end
end
