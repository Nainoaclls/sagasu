module SuppliersHelper
  # Badge tone + icon per review status; the label comes from the locales at render time
  REVIEW_STATUS = {
    "unverified" => [:outline, "fa-circle-question"],
    "verified" => [:success, "fa-circle-check"],
    "disputed" => [:danger, "fa-scale-balanced"]
  }.freeze

  def review_status_badge(review)
    tone, icon_name = REVIEW_STATUS.fetch(review.status)
    badge(tone, icon_name, t("reviews.statuses.#{review.status}"))
  end

  def review_visibility_badge(review)
    if review.visible_to_project?
      badge(:info, "fa-lock", t("reviews.visibility.project", title: review.project&.title))
    else
      badge(:outline, "fa-building", t("reviews.visibility.organization"))
    end
  end

  # Attribution is kept for oversight: approvers and the author see the name, other buyers see "A colleague".
  def review_author(review)
    return t("reviews.author.you") if review.user_id == current_user.id
    return review.user.name if current_user.approver?

    t("reviews.author.colleague")
  end

  # The average of each criterion over the given reviews (only those that rated it): [[key, average, count], …],
  # in the order of Review::CRITERIA, left out when nobody rated it
  def criteria_averages(reviews)
    Review::CRITERIA.filter_map do |key|
      scores = reviews.filter_map { |review| review.criterion(key) }
      [key, scores.sum.fdiv(scores.size), scores.size] if scores.any?
    end
  end

  # Badge tone + icon per certificate state (Homologation#state)
  HOMOLOGATION_STATES = {
    valid: [:success, "fa-circle-check"], expiring: [:warning, "fa-hourglass-half"],
    expired: [:danger, "fa-circle-xmark"], open: [:outline, "fa-infinity"]
  }.freeze

  def homologation_badge(homologation)
    state = homologation.state
    tone, icon_name = HOMOLOGATION_STATES.fetch(state)
    badge(tone, icon_name, t("homologations.states.#{state}"))
  end

  # The worst news among a supplier's certificates, for the supplier list: :expired, :expiring or nil
  def homologation_alert(supplier)
    states = supplier.homologations.map(&:state)
    (%i[expired expiring] & states).first
  end

  # The same worst news as a badge (nothing when all certificates are fine)
  def homologation_alert_badge(supplier)
    alert = homologation_alert(supplier)
    badge(alert == :expired ? :danger : :warning, "fa-certificate", t("homologations.list_alert.#{alert}")) if alert
  end

  # Defense in depth on top of the model validation: only http(s) URLs become links
  def safe_external_url(url)
    url if url.to_s.match?(%r{\Ahttps?://[^\s<>"]+\z}i)
  end

  def supplier_fact(label, value)
    missing = value.blank?
    tag.div(class: ("is-missing" if missing)) do
      safe_join([tag.dt(label),
                 tag.dd(missing ? safe_join([icon("fa-circle-question"), " #{t('helpers.to_confirm')}"]) : value)])
    end
  end
end
