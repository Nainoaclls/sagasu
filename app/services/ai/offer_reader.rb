require "timeout"

module Ai
  # Reads a supplier's reply (pasted by the buyer) and proposes the fields of an offer: price, currency,
  # lead time, conditions. It only PROPOSES: nothing is saved here, the buyer checks the prefilled form and
  # saves it. The model sees the reply and the buyer's default currency, nothing else about the project.
  # Without AI (no key, switched off, error, timeout, nothing usable) a plain pattern reader looks for
  # amounts and durations in the text, so the feature never depends on the network.
  class OfferReader
    MAX_TEXT = 6_000
    TIMEOUT = 20 # seconds the buyer waits for the model at most

    # What the plain reader looks for (see #local_fields)
    CURRENCY_MARKS = {
      "JPY" => /¥|￥|円|yen|JPY/i, "USD" => /\$|USD|dollars?/i, "EUR" => /€|EUR|euros?/i,
      "GBP" => /£|GBP|pounds?/i
    }.merge(Country::CURRENCIES.excluding("JPY", "USD", "EUR", "GBP").to_h { |code| [code, /\b#{code}\b/] }).freeze
    # The other currencies are recognised only as upper-case codes ("AED 12,000"): "try" or "pen" are words
    OTHER_CODES = Country::CURRENCIES.excluding("JPY", "USD", "EUR", "GBP").join("|").freeze
    NUMBER = /\d{1,3}(?:[ ,  ]\d{3})+(?:\.\d+)?|\d+(?:\.\d+)?/
    # "12月25日" is a date, not 25 days (hence the lookbehind); "valid 30 days" is not a lead time
    DURATION = /(?<![月\d])(\d+)\s*(?:(?:business|working|calendar)\s+)?(days?|jours?|営業日|日間|日|weeks?|semaines?|週間)/i
    LEAD_WORDS = /lead\s*time|deliver|ship|納期|納品|délai|livraison/i
    VALIDITY_WORDS = /valid|有効|validité|expir/i

    Reading = Struct.new(:price, :currency, :lead_time_days, :conditions, :status, :run, keyword_init: true) do
      def found?
        [price, lead_time_days, conditions].any?(&:present?)
      end
    end

    def initialize(project:, user:, text:)
      @project = project
      @user = user
      @text = text.to_s.strip.first(MAX_TEXT)
    end

    def call
      payload = { reply: @text, default_currency: @project.budget_currency }
      fields, status, model, output = ai_fields(payload) || local_fields

      run = @project.ai_runs.create!(user: @user, kind: :offer_reading, status: status, model: model,
                                     prompt: "#{Prompts::OFFER_READING}\n#{payload.to_json}".first(20_000),
                                     output: output.to_json.first(20_000))
      Reading.new(**fields, status: status, run: run)
    end

    private

    def ai_fields(payload)
      return unless Client.available?

      data = Timeout.timeout(TIMEOUT) do
        Client.structured(instructions: Prompts::OFFER_READING, payload: payload, schema: Prompts::OFFER_READING_SCHEMA)
      end
      fields = sanitize(data)
      fields.values.any?(&:present?) ? [fields, :succeeded, Client::MODEL, data] : nil
    rescue Timeout::Error, *Client::ERRORS => e
      Rails.logger.warn("[Ai::OfferReader] falling back: #{e.class}")
      nil
    end

    # Whatever the model returns, only sane values reach the form
    def sanitize(data)
      price = data["price"]
      days = data["lead_time_days"]
      {
        price: (price.to_d.round(2) if price.is_a?(Numeric) && price.positive? && price < 1e12),
        currency: data["currency"].presence_in(Project::CURRENCIES),
        lead_time_days: (days.to_i if days.is_a?(Numeric) && days >= 0 && days <= 1_000),
        conditions: data["conditions"].to_s.squish.first(500).presence
      }
    end

    # The first amount that comes with a currency mark, and the first duration; no conditions
    def local_fields
      fields = { price: local_price, currency: nil, lead_time_days: local_days, conditions: nil }
      fields[:currency] = local_currency if fields[:price]
      [fields, :fallback, Client::LOCAL_MODEL, fields]
    end

    def local_price
      man = @text.match(/(#{NUMBER})\s*万\s*円/)
      return amount(man[1]) * 10_000 if man

      before = /(?:¥|￥|£|\$|€|(?i:JPY|USD|EUR|GBP)|\b(?:#{OTHER_CODES}))\s*(#{NUMBER})/
      after = /(#{NUMBER})\s*(?:円|(?i:yen|JPY|USD|EUR|GBP|dollars?|euros?|pounds?)|€|£|\b(?:#{OTHER_CODES})\b)/
      match = @text.match(before) || @text.match(after)
      amount(match[1]) if match && amount(match[1]).positive?
    end

    # "1,250,000" and "12 500" are one number; commas, spaces and no-break spaces are thousands separators
    def amount(text)
      BigDecimal(text.gsub(/[ ,  ]/, ""))
    end

    def local_currency
      CURRENCY_MARKS.find { |_, mark| @text.match?(mark) }&.first
    end

    def local_days
      found = @text.to_enum(:scan, DURATION).map { Regexp.last_match }
                   .reject { |match| match.pre_match.last(25).match?(VALIDITY_WORDS) }
      best = found.find { |match| match.pre_match.last(40).match?(LEAD_WORDS) } || found.first
      return unless best

      best[2].match?(/week|semaine|週/i) ? best[1].to_i * 7 : best[1].to_i
    end
  end
end
