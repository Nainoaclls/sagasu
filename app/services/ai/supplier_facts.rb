module Ai
  # The facts Sagasu can vouch for about a candidate supplier, each with an id: its record (category, delivery,
  # capacity, lead time, certifications), what the team's reviews say (counts and averages only), and its track
  # record on the projects the buyer may open (invitations answered, contracts won; never a price).
  #
  # The model cites these ids as its evidence instead of writing evidence itself: an id that is not one of the
  # candidate's own facts is dropped, so what the buyer reads as evidence always comes from a real record.
  # Written in English, like everything stored from the AI.
  class SupplierFacts
    Fact = Struct.new(:id, :text, keyword_init: true)

    def initialize(area:, context:, projects:)
      @area = area
      @context = context
      @projects = projects
    end

    def for(supplier)
      @cache ||= {}
      @cache[supplier.id] ||= build(supplier)
    end

    # The texts of the cited ids that really belong to this supplier, in the order cited, at most `limit`
    def resolve(supplier, ids, limit: 4)
      known = self.for(supplier).index_by(&:id)
      Array(ids).map(&:to_s).uniq.filter_map { |id| known[id]&.text }.first(limit)
    end

    private

    def build(supplier)
      prefix = "s#{supplier.id}"
      [
        fact("#{prefix}-category", "Supplies #{supplier.category_label(locale: :en).downcase}"),
        fact("#{prefix}-location", "Based in #{supplier.location}"),
        (fact("#{prefix}-area", "Delivers to #{@area}") if @area.present? && supplier.delivers_to?(@area)),
        (fact("#{prefix}-capacity", "Capacity: #{supplier.capacity_label(locale: :en)}") if supplier.monthly_capacity),
        (fact("#{prefix}-lead", "Lead time: #{supplier.lead_time_days} days") if supplier.lead_time_days),
        (if supplier.certifications.any?
           fact("#{prefix}-certs",
                "Certified: #{supplier.certifications.first(3).join(', ')}")
         end),
        homologation_fact(prefix, supplier),
        reviews_fact(prefix, supplier),
        *track_record_facts(prefix, supplier)
      ].compact
    end

    # Only certificates still valid: an expired one is not evidence
    def homologation_fact(prefix, supplier)
      current = supplier.homologations.select(&:current?).first(2)
      return if current.empty?

      texts = current.map do |homologation|
        until_date = " until #{homologation.expires_on.iso8601}" if homologation.expires_on
        "#{homologation.certificate}#{until_date}"
      end
      fact("#{prefix}-homologation", "Valid certificate: #{texts.join(', ')}")
    end

    def reviews_fact(prefix, supplier)
      average = @context.verified_average(supplier)
      count = @context.observations_for(supplier)[:verified_count].to_i
      fact("#{prefix}-reviews", "#{count} verified team review(s), average #{average}/5") if average && count.positive?
    end

    def track_record_facts(prefix, supplier)
      card = SupplierScorecard.new(supplier, projects: @projects)
      [
        (if card.invited.positive?
           fact("#{prefix}-answered",
                "Answered #{card.answered} of #{card.invited} invitation(s)")
         end),
        (fact("#{prefix}-won", "Won #{card.won} contract(s) on earlier projects") if card.won.positive?),
        (if card.deliveries.positive?
           fact("#{prefix}-delivery", "Delivered on time #{card.on_time} of #{card.deliveries} time(s)")
         end)
      ]
    end

    def fact(id, text)
      Fact.new(id: id, text: text)
    end
  end
end
