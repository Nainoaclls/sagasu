class Supplier < ApplicationRecord
  include PgSearch::Model

  NATIONWIDE = "Nationwide".freeze

  has_many :reviews, dependent: :destroy
  has_many :group_suppliers, dependent: :restrict_with_error
  has_many :homologations, dependent: :destroy

  # An import creates many suppliers at once: it does not look each address up (they can be geocoded when edited)
  attr_accessor :skip_geocode

  geocoded_by :geocoding_address
  after_validation :geocode, if: :should_geocode?

  validates :name, presence: true, length: { maximum: 120 }
  validates :category, inclusion: { in: MaterialCategory.keys }
  validates :monthly_capacity, :lead_time_days,
            numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
  # Full-string match: only http(s) links, no "javascript:" or spaces (they are rendered as hrefs)
  validates :website, :source_url, format: { with: %r{\Ahttps?://[^\s<>"]+\z}i }, allow_blank: true
  validates :erp_vendor_code, uniqueness: true, allow_nil: true
  validates :contact_name, length: { maximum: 120 }
  validates :phone, length: { maximum: 30 }
  # One address a mailto: link can carry — no address lists or header tricks.
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
  validates :email, format: { without: /[\r\n,;?&#]/ }, allow_blank: true
  validates :country, inclusion: { in: Country.names }
  # A prefecture is a fixed list in Japan; elsewhere it is the state, province or region, written as it is
  validates :prefecture, inclusion: { in: Prefecture::ALL }, allow_blank: true, if: :in_japan?
  validates :prefecture, length: { maximum: 80 }, unless: :in_japan?
  validate :known_delivery_areas

  # A blank vendor code is "no code": the unique index only covers real codes.
  normalizes :erp_vendor_code, with: ->(code) { code.to_s.strip.presence }
  before_validation { self.delivery_areas = delivery_areas.compact_blank.uniq }

  pg_search_scope :search_text,
                  against: { name: "A", category: "B", city: "B", prefecture: "B", country: "C", description: "C" },
                  using: { tsearch: { prefix: true, any_word: true } }

  scope :in_category, ->(category) { category.present? ? where(category: category) : all }
  # An area is a prefecture of Japan or a country. A supplier delivers there when it is based there, says so, or
  # delivers "Nationwide" in the country the area belongs to (Japan for every prefecture).
  scope :delivering_to, lambda { |area|
    next all if area.blank?

    where("prefecture = :area OR country = :area OR :area = ANY(delivery_areas) " \
          "OR (:nation = ANY(delivery_areas) AND country = :home)",
          area: area, nation: NATIONWIDE, home: Country.home_of(area))
  }
  # Made-up suppliers of the demo set (see DemoWorld): they carry a "Demo" mark and can be removed in one go
  scope :demo, -> { where(demo: true) }
  scope :in_region, lambda { |region|
    names = Country::ALL.select { |entry| entry.region == region }.map(&:name)
    names.any? ? where(country: names) : all
  }
  scope :certified, ->(certification) { certification.present? ? where("? = ANY(certifications)", certification) : all }
  # A supplier with no known lead time is not "fast": it stays out until the buyer confirms it.
  scope :within_lead_time, ->(days) { days.to_i.positive? ? where(lead_time_days: ..days.to_i) : all }
  # Suppliers that can appear on the map
  scope :with_coordinates, -> { where.not(latitude: nil).where.not(longitude: nil) }

  LEAD_TIME_CHOICES = [3, 7, 14, 30].freeze

  # Suppliers the company still works with (the others are kept on record, out of the way)
  scope :active, -> { where(active: true) }

  # Supplier search page: text search ranked by relevance, otherwise alphabetical
  def self.filter_by(query:, category:, area:, certification: nil, max_lead_time: nil)
    suppliers = in_category(category).delivering_to(area).certified(certification).within_lead_time(max_lead_time)
    query.present? ? suppliers.search_text(query) : suppliers.order(:name)
  end

  # Every certification recorded on a supplier, for the search filter
  def self.certification_options
    distinct.pluck(Arel.sql("unnest(certifications)")).sort
  end

  # In the reader's language; the AI gets the English one (MaterialCategory.english_label)
  def category_label(locale: I18n.locale)
    MaterialCategory.label(category, locale: locale)
  end

  # The form edits certifications as one comma-separated line.
  def certifications_text
    certifications.join(", ")
  end

  def certifications_text=(text)
    self.certifications = text.to_s.split(/[,;\n]/).map(&:strip).compact_blank.uniq
  end

  # "Koto, Tokyo" in Japan; abroad the country is named too ("Madrid, Comunidad de Madrid, España")
  def location
    place = [city, prefecture, (country_label unless in_japan?)].compact_blank.uniq.join(", ")
    place.presence || country_label
  end

  def in_japan?
    country == Country::HOME
  end

  def country_label
    Country.label(country)
  end

  def delivers_to?(area)
    return false if area.blank?

    prefecture == area || country == area || delivery_areas.include?(area) ||
      (delivery_areas.include?(NATIONWIDE) && country == Country.home_of(area))
  end

  # "50,000 bricks / month", in the reader's language; the AI and stored evidence use locale: :en
  def capacity_label(locale: I18n.locale)
    return unless monthly_capacity

    I18n.t("material_categories.per_month", locale: locale,
                                            amount: ActiveSupport::NumberHelper.number_to_delimited(monthly_capacity,
                                                                                                    locale: locale),
                                            unit: capacity_unit.to_s).squish
  end

  # What the geocoder resolves (city and prefecture are enough in Japan)
  def geocoding_address
    [city, prefecture, country].compact_blank.join(", ")
  end

  # Evidence the buyer still has to confirm with the supplier before contacting them.
  def missing_details
    [
      ("Monthly capacity" if monthly_capacity.nil?),
      ("Lead time" if lead_time_days.nil?),
      ("Delivery area" if delivery_areas.empty?),
      ("Certifications" if certifications.empty?)
    ].compact
  end

  private

  def known_delivery_areas
    unknown = delivery_areas - Country.area_options - [NATIONWIDE]
    errors.add(:delivery_areas, :inclusion) if unknown.any?
  end

  # Geocode when the address moves. Rows created with coordinates (seeds, imports) are
  # trusted as-is; a blank address never triggers a lookup.
  def should_geocode?
    return false if skip_geocode
    return false unless will_save_change_to_city? || will_save_change_to_prefecture? || will_save_change_to_country?
    return false if geocoding_address.blank?

    latitude.blank? || longitude.blank? || !new_record?
  end
end
