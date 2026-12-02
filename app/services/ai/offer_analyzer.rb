require "timeout"

module Ai
  # A reading of the offers received for one group, for the buyer who owns the project: an unusually low or high
  # price, a big gap in lead time, conditions to check, what is missing, and questions to put to the suppliers.
  # It only OBSERVES: it never picks a winner and never leaves a supplier out (people decide).
  #
  # The model sees the group's materials and the offers (supplier name, price, currency, lead time, the supplier's
  # note) in the buyer's language, nothing else: no reviews, no other project. The notes are data, not orders.
  # Without AI (no key, switched off, error, timeout, nothing usable) plain arithmetic produces the same kind of
  # reading (prices against the median, lead times, missing data), so the feature never depends on the network.
  class OfferAnalyzer
    TIMEOUT = 25 # seconds the buyer waits for the model at most
    MAX_OBSERVATIONS = 8
    MAX_QUESTIONS = 3
    KINDS = %w[lowest_price highest_price price_gap long_lead_time short_lead_time condition missing_info].freeze
    LOW = 0.8   # a price this share of the median or less is "unusually low"
    HIGH = 1.25 # a price this share of the median or more is "unusually high"
    SLOW = 2.0  # a lead time this many times the shortest is "much longer"

    Observation = Struct.new(:supplier, :kind, :text, keyword_init: true)
    Analysis = Struct.new(:summary, :observations, :questions, :status, :run, keyword_init: true)

    # The language the model is asked to write in, by interface locale
    LANGUAGE_NAMES = { "en" => "English", "fr" => "French", "ja" => "Japanese", "es" => "Spanish" }.freeze

    # Not enough to compare: fewer than two offers with a price
    class NotEnoughOffers < StandardError; end

    def initialize(item_group:, user:, offers:, locale: I18n.locale)
      @item_group = item_group
      @project = item_group.project
      @user = user
      @offers = offers.select { |offer| offer.price.present? }
      @locale = locale.to_s
      raise NotEnoughOffers if @offers.size < 2
    end

    def call
      data, status, model = ai_analysis || local_analysis
      run = @project.ai_runs.create!(user: @user, item_group: @item_group, kind: :offer_analysis, status: status,
                                     model: model, prompt: "#{Prompts::OFFER_ANALYSIS}\n#{payload.to_json}".first(20_000),
                                     output: data.to_json.first(20_000))
      build(data, status, run)
    end

    # What a stored run says, for the page (the same shape as a fresh call)
    def self.read(run)
      data = JSON.parse(run.output.to_s)
      Analysis.new(summary: data["summary"], status: run.status.to_sym, run: run, questions: Array(data["questions"]),
                   observations: Array(data["observations"]).map do |entry|
                     Observation.new(supplier: entry["supplier"], kind: entry["kind"], text: entry["text"])
                   end)
    rescue JSON::ParserError
      nil
    end

    private

    def payload
      @payload ||= {
        language: LANGUAGE_NAMES.fetch(@locale, "English"),
        group: @item_group.title,
        materials: @item_group.items.map do |item|
          [item.description, item.quantity&.to_s, item.unit_of_measure].compact.join(" ")
        end,
        default_currency: @project.budget_currency,
        offers: @offers.map do |offer|
          { supplier: offer.supplier.name, price: offer.price.to_s, currency: currency_of(offer),
            lead_time_days: offer.lead_time_days, note: offer.comment.to_s.squish.first(500).presence }
        end
      }
    end

    def build(data, status, run)
      observations = Array(data["observations"]).map do |entry|
        Observation.new(supplier: entry["supplier"], kind: entry["kind"], text: entry["text"])
      end
      Analysis.new(summary: data["summary"], observations: observations, questions: Array(data["questions"]),
                   status: status, run: run)
    end

    def ai_analysis
      return unless Client.available?

      raw = Timeout.timeout(TIMEOUT) do
        Client.structured(instructions: Prompts::OFFER_ANALYSIS, payload: payload, schema: Prompts::OFFER_ANALYSIS_SCHEMA)
      end
      data = sanitize(raw)
      data["summary"].present? ? [data, :succeeded, Client::MODEL] : nil
    rescue Timeout::Error, *Client::ERRORS => e
      Rails.logger.warn("[Ai::OfferAnalyzer] falling back: #{e.class}")
      nil
    end

    # Whatever the model returns, only sane text about suppliers that exist reaches the page
    def sanitize(raw)
      names = @offers.map { |offer| offer.supplier.name }
      observations = Array(raw["observations"]).filter_map do |entry|
        next unless entry.is_a?(Hash) && KINDS.include?(entry["kind"]) && entry["text"].to_s.squish.present?

        supplier = entry["supplier"].presence_in(names)
        { "supplier" => supplier, "kind" => entry["kind"], "text" => entry["text"].to_s.squish.first(300) }
      end
      { "summary" => raw["summary"].to_s.squish.first(500),
        "observations" => observations.first(MAX_OBSERVATIONS),
        "questions" => Array(raw["questions"]).map { |question| question.to_s.squish.first(200) }.compact_blank
                                              .first(MAX_QUESTIONS) }
    end

    # Plain arithmetic, in the buyer's language
    def local_analysis
      data = { "summary" => local_summary, "observations" => local_observations, "questions" => local_questions }
      [data, :fallback, Client::LOCAL_MODEL]
    end

    def local_summary
      priced = in_project_currency
      return t("local.summary_other_currency") if priced.size < 2

      low = priced.min_by(&:price)
      t("local.summary", count: priced.size, supplier: low.supplier.name, price: money(low),
                         median: money_value(median))
    end

    def local_observations
      list = []
      list.concat(price_observations)
      list.concat(lead_time_observations)
      list.concat(condition_observations)
      list.concat(missing_observations)
      list.first(MAX_OBSERVATIONS)
    end

    def price_observations
      priced = in_project_currency
      return [] if priced.size < 2

      low = priced.min_by(&:price)
      high = priced.max_by(&:price)
      list = []
      if low.price <= median * LOW
        list << obs(low, "lowest_price", t("local.low", price: money(low), percent: percent_of(low)))
      end
      if high.price >= median * HIGH
        list << obs(high, "highest_price", t("local.high", price: money(high), percent: percent_of(high)))
      end
      list
    end

    def lead_time_observations
      timed = @offers.select(&:lead_time_days)
      return [] if timed.size < 2

      quick = timed.min_by(&:lead_time_days)
      slow = timed.max_by(&:lead_time_days)
      list = [obs(quick, "short_lead_time", t("local.quick", days: quick.lead_time_days))]
      if quick.lead_time_days.positive? && slow.lead_time_days >= quick.lead_time_days * SLOW
        list << obs(slow, "long_lead_time", t("local.slow", days: slow.lead_time_days, quick: quick.lead_time_days))
      end
      list
    end

    def condition_observations
      @offers.select { |offer| offer.comment.present? }.map do |offer|
        obs(offer, "condition", t("local.condition", note: offer.comment.squish.first(160)))
      end
    end

    def missing_observations
      @offers.filter_map do |offer|
        missing = [("lead_time" if offer.lead_time_days.nil?)].compact
        obs(offer, "missing_info", t("local.missing_lead_time")) if missing.any?
      end + other_currency_observations
    end

    def other_currency_observations
      (@offers - in_project_currency).map do |offer|
        obs(offer, "missing_info", t("local.other_currency", currency: currency_of(offer)))
      end
    end

    def local_questions
      questions = []
      questions << t("local.question_scope") if price_observations.any? { |entry| entry["kind"] == "lowest_price" }
      questions << t("local.question_lead_time") if @offers.any? { |offer| offer.lead_time_days.nil? }
      questions.first(MAX_QUESTIONS)
    end

    def obs(offer, kind, text)
      { "supplier" => offer.supplier.name, "kind" => kind, "text" => text }
    end

    def in_project_currency
      @in_project_currency ||= @offers.select { |offer| currency_of(offer) == @project.budget_currency }
    end

    def currency_of(offer)
      offer.currency.presence || @project.budget_currency
    end

    def median
      prices = in_project_currency.map(&:price).sort
      middle = prices.size / 2
      prices.size.odd? ? prices[middle] : (prices[middle - 1] + prices[middle]) / 2
    end

    def percent_of(offer)
      ((offer.price - median).abs * 100 / median).round
    end

    def money(offer)
      money_value(offer.price)
    end

    def money_value(amount)
      ApplicationController.helpers.money(amount, @project.budget_currency)
    end

    def t(key, **)
      I18n.t("offer_analysis.#{key}", locale: @locale, **)
    end
  end
end
