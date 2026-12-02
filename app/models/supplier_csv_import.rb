require "csv"

# Reads a CSV of suppliers (from Excel, in UTF-8 or Shift-JIS) and says, line by line, what would happen: a new
# supplier, a duplicate of one already on record (skipped), or a line with problems (shown with the reasons).
# Nothing is saved here: the buyer sees the preview, then confirms (SupplierImportsController).
class SupplierCsvImport
  MAX_BYTES = 200.kilobytes
  MAX_ROWS = 300

  # Columns the file may carry (the header names, in any case); the values go through Supplier's own validations
  COLUMNS = %w[name category email phone contact_name city prefecture country website description lead_time_days
               monthly_capacity capacity_unit certifications delivery_areas erp_vendor_code].freeze
  # "state", "province" and "region" are the prefecture of a supplier outside Japan
  ALIASES = { "supplier" => "name", "company" => "name", "tel" => "phone", "telephone" => "phone",
              "contact" => "contact_name", "lead_time" => "lead_time_days", "capacity" => "monthly_capacity",
              "vendor_code" => "erp_vendor_code", "state" => "prefecture", "province" => "prefecture",
              "region" => "prefecture" }.freeze

  # What the confirmation may set on a supplier (the token carries it, signed, from the preview)
  ASSIGNABLE = (COLUMNS - %w[certifications delivery_areas] + %w[certifications_text delivery_areas]).freeze

  Row = Struct.new(:line, :attributes, :prepared, :status, :messages, keyword_init: true)

  class Unreadable < StandardError; end

  attr_reader :rows, :truncated

  def self.template
    samples = [
      ["Kanto Clayworks", "masonry", "sales@kanto.example", "03-1234-5678", "Aiko Tanaka", "Koto", "Tokyo", "Japan",
       "https://kanto.example", "Facing bricks and blocks", "14", "50000", "bricks", "JIS A 5210; ISO 9001",
       "Tokyo; Kanagawa", "V-1001"],
      ["Ladrillos del Turia", "masonry", "ventas@turia.example", "+34 960 000 000", "Lucía García", "Valencia",
       "Comunidad Valenciana", "Spain", "https://turia.example", "Facing bricks and hollow blocks", "9", "120000",
       "bricks", "EN 771-1", "Spain; Portugal", "V-2001"]
    ]
    csv = CSV.generate do |out|
      out << COLUMNS
      samples.each { |sample| out << sample }
    end
    "﻿#{csv}"
  end

  # A supplier from what the preview carried: nil when it is not valid or already on record (nothing is raised)
  def self.create_from(prepared)
    supplier = Supplier.new(prepared.to_h.slice(*ASSIGNABLE))
    supplier.skip_geocode = true
    return if supplier.name.blank? || on_record?(supplier)

    supplier if supplier.save
  end

  def self.on_record?(supplier)
    return Supplier.exists?(erp_vendor_code: supplier.erp_vendor_code) if supplier.erp_vendor_code.present?

    same_name = Supplier.where("lower(name) = ?", supplier.name.downcase)
    supplier.email.present? ? same_name.exists?(email: supplier.email) : same_name.exists?
  end

  def initialize(text)
    raise Unreadable, :too_big if text.bytesize > MAX_BYTES

    @records = parse(decode(text))
    @truncated = @records.size > MAX_ROWS
    @rows = analyse(@records.first(MAX_ROWS))
  end

  def new_rows
    rows.select { |row| row.status == :new }
  end

  def counts
    rows.group_by(&:status).transform_values(&:size)
  end

  private

  # Excel in Japan saves CSV as Shift-JIS: UTF-8 first, then Windows-31J
  def decode(text)
    utf8 = text.dup.force_encoding(Encoding::UTF_8)
    return utf8.delete_prefix("﻿") if utf8.valid_encoding?

    text.dup.force_encoding("Windows-31J").encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
  end

  def parse(text)
    separator = [",", ";", "\t"].max_by { |candidate| text.lines.first.to_s.count(candidate) }
    table = CSV.parse(text, headers: true, col_sep: separator, skip_blanks: true)
    raise Unreadable, :no_name_column unless table.headers.compact.map { |header| column_of(header) }.include?("name")

    table.map.with_index(2) { |record, line| [line, normalise(record)] }
  rescue CSV::MalformedCSVError
    raise Unreadable, :malformed
  end

  def column_of(header)
    key = header.to_s.strip.downcase.tr(" -", "__")
    ALIASES.fetch(key, key)
  end

  def normalise(record)
    record.to_h.each_with_object({}) do |(header, value), attributes|
      column = column_of(header)
      attributes[column] = value.to_s.strip if COLUMNS.include?(column) && value.present?
    end
  end

  def analyse(records)
    seen = []
    records.map do |line, attributes|
      row = Row.new(line: line, attributes: attributes, prepared: prepare(attributes), status: :new, messages: [])
      check(row, seen)
      row
    end
  end

  # A supplier already on record, or twice in the file, is a duplicate (skipped); otherwise it is valid or not
  def check(row, seen)
    supplier = build(row.prepared)
    keys = identities(supplier)
    if supplier.name.present? && (keys.intersect?(seen) || self.class.on_record?(supplier))
      row.status = :duplicate
    elsif !supplier.valid?
      row.status = :invalid
      row.messages = supplier.errors.full_messages
    else
      seen.concat(keys)
    end
  end

  def build(prepared)
    Supplier.new(prepared).tap { |supplier| supplier.skip_geocode = true }
  end

  # The attributes of a supplier, with the category read by key or by label and the lists split
  def prepare(attributes)
    prepared = attributes.except("certifications", "delivery_areas")
    prepared["category"] = category_key(attributes["category"]) if attributes["category"]
    # "ES", "Spain" or "España" all name Spain; no country column means Japan; anything else stays as written (refused)
    prepared["country"] = Country.find(attributes["country"])&.name || attributes["country"] if attributes["country"]
    prepared["certifications_text"] = attributes["certifications"].to_s.tr(";", ",") if attributes["certifications"]
    if attributes["delivery_areas"]
      prepared["delivery_areas"] = attributes["delivery_areas"].to_s.split(/[;,]/).map(&:strip)
    end
    prepared
  end

  # "masonry" or "Masonry & bricks": either names the category; anything else stays as written (and is refused)
  def category_key(value)
    text = value.to_s.strip.downcase
    MaterialCategory.keys.find do |key|
      key == text || MaterialCategory.labels_for(key).map(&:downcase).include?(text)
    end || value
  end

  # What makes a line the same supplier as another: the vendor code, or the name with the e-mail
  def identities(supplier)
    [(["code", supplier.erp_vendor_code] if supplier.erp_vendor_code.present?),
     (["name", supplier.name.to_s.downcase, supplier.email.to_s.downcase] if supplier.name.present?)].compact
  end
end
