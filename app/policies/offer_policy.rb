class OfferPolicy < ApplicationPolicy
  # Offers are recorded by the buyer who owns the project, once the approval is approved.
  def create?
    owner_of_approved?
  end

  def update?
    owner_of_approved?
  end

  def award?
    owner_of_approved?
  end

  # Taking an award back: only while it stands and the order is not placed (reopen the order first)
  def unaward?
    owner_of_approved? && record.awarded? && !record.approval.project.closed?
  end

  # Opening the attached quote: same audience as the offer itself
  def document?
    owner_of_approved?
  end

  # Telling the suppliers how it ended: once something is awarded, where mail is set up
  def announce?
    Rails.configuration.x.supplier_mail && owner_of_approved? && record.approval.offers.exists?(awarded: true)
  end

  # The CSV of every supplier's answer: prices, so the owner only (a built offer stands for the approval)
  def export?
    owner_of_approved?
  end

  # Having a pasted reply read to prefill the form (nothing is saved)
  def read?
    owner_of_approved?
  end

  # The purchase order of the awarded offer, only once there actually is one
  def purchase_order?
    owner_of_approved? && record.awarded?
  end

  # Recording when the awarded supplier delivered: once the order is placed
  def delivered?
    owner_of_approved? && record.awarded? && record.approval.project.closed?
  end

  private

  def owner_of_approved?
    record.approval.approved? && record.approval.project.user_id == user.id
  end
end
