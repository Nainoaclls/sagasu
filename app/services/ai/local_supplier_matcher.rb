module Ai
  # Sagasu's own matching, used when no API key is set or the AI call fails.
  # Transparent scoring on the same evidence the model sees, cited by the same fact ids (SupplierFacts).
  class LocalSupplierMatcher
    # The kinds of fact it cites, best first (the suffix of a SupplierFacts id)
    CITED = %w[area capacity lead homologation certs reviews delivery won location].freeze

    def initialize(category:, area:, context:, facts:)
      @category = category
      @area = area
      @context = context
      @facts = facts
    end

    # A supplier that delivers to the project area always comes before one that does not, however well the other
    # one scores (good reviews abroad do not bring bricks to Saitama); then one in the same country as the site
    # before one abroad; then the score, then the name
    def suggestions(candidates, limit:)
      ranked = candidates.sort_by do |supplier|
        [delivers?(supplier) ? 0 : 1, same_country?(supplier) ? 0 : 1, -score(supplier), supplier.name]
      end.first(limit)
      ranked.map do |supplier|
        { "supplier_id" => supplier.id, "reason" => reason(supplier), "evidence_ids" => evidence_ids(supplier),
          "missing_info" => [] }
      end
    end

    private

    # Without an area on the project, everyone is in the running
    def delivers?(supplier)
      @area.blank? || supplier.delivers_to?(@area)
    end

    def same_country?(supplier)
      @area.blank? || supplier.country == Country.home_of(@area)
    end

    def score(supplier)
      fit_score(supplier) + track_record_score(supplier)
    end

    def fit_score(supplier)
      score = supplier.category == @category ? 3.0 : 0.0
      score += 2 if supplier.delivers_to?(@area)
      score += 1 if supplier.monthly_capacity
      score += 1 if supplier.lead_time_days&.<=(14)
      score += 0.5 if supplier.certifications.any?
      score
    end

    # Verified reviews move the score a little; a declined suggestion is a hint, never an exclusion
    def track_record_score(supplier)
      average = @context.verified_average(supplier)
      score = average ? (average - 3) * 0.5 : 0
      score -= 0.5 if @context.declined_ids.include?(supplier.id)
      score
    end

    def reason(supplier)
      parts = ["Specialises in #{supplier.category_label(locale: :en).downcase}"]
      parts << "delivers to #{@area}" if supplier.delivers_to?(@area)
      parts << "reports #{supplier.capacity_label(locale: :en)}" if supplier.capacity_label
      parts << "quotes #{supplier.lead_time_days}-day lead times" if supplier.lead_time_days
      "#{parts.to_sentence}."
    end

    # The supplier's own facts, the most telling first (delivery, capacity, lead time, certifications, reviews...)
    def evidence_ids(supplier)
      ids = @facts.for(supplier).map(&:id)
      CITED.filter_map { |kind| ids.find { |id| id.end_with?("-#{kind}") } }.first(4)
    end
  end
end
