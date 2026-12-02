# The countries Sagasu knows, grouped in four regions. A plain Ruby object, no table: a supplier keeps the English
# name in `suppliers.country` (as it always did, "Japan"), and screens show the name in the reader's language.
#
# Besides the name, each country carries what Sagasu needs to treat a foreign supplier well: its usual currency, and
# the language its invitations are written in (see RfqInvitationBuilder.default_language).
class Country
  REGIONS = %w[asia_pacific europe americas middle_east_africa].freeze
  HOME = "Japan".freeze

  Entry = Struct.new(:code, :name, :region, :currency, :language)

  # code, English name, region, usual currency, invitation language
  ALL = [
    %w[JP Japan asia_pacific JPY ja], %w[KR South\ Korea asia_pacific KRW en], %w[CN China asia_pacific CNY en],
    %w[TW Taiwan asia_pacific TWD en], %w[SG Singapore asia_pacific SGD en], %w[MY Malaysia asia_pacific MYR en],
    %w[TH Thailand asia_pacific THB en], %w[VN Vietnam asia_pacific VND en], %w[ID Indonesia asia_pacific IDR en],
    %w[PH Philippines asia_pacific PHP en], %w[IN India asia_pacific INR en], %w[AU Australia asia_pacific AUD en],
    %w[NZ New\ Zealand asia_pacific NZD en],
    %w[FR France europe EUR fr], %w[ES Spain europe EUR es], %w[PT Portugal europe EUR en],
    %w[DE Germany europe EUR en], %w[IT Italy europe EUR en], %w[GB United\ Kingdom europe GBP en],
    %w[IE Ireland europe EUR en], %w[NL Netherlands europe EUR en], %w[BE Belgium europe EUR fr],
    %w[CH Switzerland europe CHF en], %w[PL Poland europe PLN en], %w[SE Sweden europe SEK en],
    %w[CZ Czechia europe CZK en], %w[GR Greece europe EUR en],
    %w[US United\ States americas USD en], %w[CA Canada americas CAD en], %w[MX Mexico americas MXN es],
    %w[BR Brazil americas BRL en], %w[AR Argentina americas ARS es], %w[CL Chile americas CLP es],
    %w[CO Colombia americas COP es], %w[PE Peru americas PEN es],
    %w[AE United\ Arab\ Emirates middle_east_africa AED en], %w[SA Saudi\ Arabia middle_east_africa SAR en],
    %w[QA Qatar middle_east_africa QAR en], %w[TR Turkey middle_east_africa TRY en],
    %w[EG Egypt middle_east_africa EGP en], %w[MA Morocco middle_east_africa MAD fr],
    %w[ZA South\ Africa middle_east_africa ZAR en], %w[NG Nigeria middle_east_africa NGN en],
    %w[KE Kenya middle_east_africa KES en]
  ].map { |row| Entry.new(*row) }.freeze

  # Currencies without a fraction in everyday use: shown without decimals
  ZERO_DECIMAL = %w[JPY KRW VND CLP].freeze

  # Offers and budgets use these, the three the app began with first
  CURRENCIES = (%w[JPY USD EUR] + ALL.map(&:currency)).uniq.freeze

  class << self
    def names
      ALL.map(&:name)
    end

    def regions_with_countries
      REGIONS.index_with { |region| ALL.select { |entry| entry.region == region } }
    end

    # By English name, ISO code, or the name in any language Sagasu speaks ("Japón", "日本", "ES")
    def find(value)
      text = value.to_s.strip.downcase
      return if text.empty?

      ALL.find do |entry|
        [entry.name, entry.code].any? { |known| known.downcase == text } ||
          I18n.available_locales.any? { |locale| label(entry.name, locale: locale).downcase == text }
      end
    end

    def named(name)
      ALL.find { |entry| entry.name == name }
    end

    # The English name as stored -> the name in the reader's language (the stored name when unknown)
    def label(name, locale: I18n.locale)
      entry = named(name)
      return name.to_s unless entry

      I18n.t("countries.names.#{entry.code}", locale: locale, default: entry.name)
    end

    def region_label(region)
      I18n.t("countries.regions.#{region}")
    end

    def currency_of(name)
      named(name)&.currency
    end

    # The language an invitation to a supplier of this country is written in; English when nothing says otherwise
    def language_of(name)
      language = named(name)&.language
      RfqInvitationBuilder::LANGUAGES.include?(language) ? language : "en"
    end

    # The country an area belongs to: a prefecture is in Japan, a country is itself. Anything else is taken to be
    # Japan, where the app began, so a free-text area still matches what it always matched.
    def home_of(area)
      named(area)&.name || HOME
    end

    # What a project can be delivered to, and a supplier can deliver to: the prefectures of Japan, and every country
    def area_options
      Prefecture::ALL + names
    end
  end
end
