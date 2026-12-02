# The purchase order (PDF) of the awarded offer, generated on the fly — no AI involved.
# The materials and quantities come from the approval's frozen snapshot (only the groups where
# the awarded supplier figures); the price, lead time and conditions come from the offer itself.
# The buyer's digital hanko (name + date) closes the document, like the approval form's seals.
class PurchaseOrderDocument
  PAGE_SIZE = "A4".freeze
  JP_FONT_PATH = Rails.root.join("app/assets/fonts/NotoSansJP.ttf").to_s
  INK = "1E2F36".freeze
  SLATE = "326273".freeze
  MUTED = "6B7A80".freeze
  HANKO_INK = "C0392B".freeze
  HANKO_BOX = 68

  def initialize(offer, locale: I18n.locale)
    @offer = offer
    @approval = offer.approval
    @project = @approval.project
    @locale = locale.to_s.presence_in(%w[en fr ja es]) || "en"
  end

  def render
    I18n.with_locale(@locale) { build.render }
  end

  def filename
    "sagasu-purchase-order-#{reference}-#{@locale}.pdf"
  end

  # PO-<approval id>-<offer id>: short, unique, traceable back to the approval and the offer
  def reference
    "PO-#{@approval.id}-#{@offer.id}"
  end

  private

  def build
    Prawn::Fonts::AFM.hide_m17n_warning = true
    Prawn::Document.new(page_size: PAGE_SIZE, margin: 50, info: pdf_info).tap do |pdf|
      @pdf = pdf
      setup_fonts
      header
      parties
      awarded_supplier
      materials_sections
      terms
      buyer_seal
      footer
    end
  end

  def pdf_info
    { Title: "#{t('title')} #{reference}", Author: "Sagasu", CreationDate: Time.current }
  end

  # Japanese text needs the bundled TTF; English, French and Spanish stay on the built-in Helvetica, but the
  # TTF is registered everywhere so a Japanese name still prints on an EN/FR document.
  def setup_fonts
    @pdf.font_families.update(
      "NotoSansJP" => { normal: JP_FONT_PATH, bold: JP_FONT_PATH, italic: JP_FONT_PATH }
    )
    @pdf.font("NotoSansJP") if japanese?
  end

  def japanese?
    @locale == "ja"
  end

  def header
    @pdf.text "Sagasu", size: 12, color: MUTED
    @pdf.text t("title"), size: 22, style: :bold, color: SLATE
    @pdf.move_down 4
    @pdf.text reference, size: 11, color: INK, style: :bold
    rule
  end

  def parties
    rows = [
      [t("labels.project"), @project.title],
      [t("labels.rfq"), t("labels.rfq_value", id: @approval.id, date: I18n.l(@approval.submitted_at.to_date))],
      [t("labels.buyer"), @project.user.name],
      [t("labels.issued_on"), I18n.l(Date.current)]
    ]
    labeled_table(rows)
    @pdf.move_down 12
  end

  # The awarded supplier: name, address and contact from the company's own records
  def awarded_supplier
    supplier = @offer.supplier
    @pdf.text t("labels.supplier"), size: 12, style: :bold, color: SLATE
    @pdf.move_down 6
    address = [supplier.prefecture, supplier.city, supplier.country].compact_blank.join(", ")
    rows = [
      [t("labels.supplier_name"), supplier.name],
      [t("labels.address"), address.presence || "—"],
      [t("labels.contact"), contact_line(supplier)]
    ]
    labeled_table(rows)
    @pdf.move_down 12
  end

  def contact_line(supplier)
    parts = [supplier.contact_name, supplier.email, supplier.phone].compact_blank
    parts.presence&.join(" · ") || "—"
  end

  # Only the snapshot groups where the awarded supplier figures: what this order actually covers
  def materials_sections
    covered_groups.each do |group|
      @pdf.start_new_page if @pdf.cursor < 160
      @pdf.text group["title"], size: 13, style: :bold, color: INK
      @pdf.move_down 6
      rows = [[t("columns.description"), t("columns.quantity"), t("columns.unit")]] +
             Array(group["items"]).map do |item|
               quantity = Item.format_quantity(item["quantity"], locale: @locale)
               [item["description"], quantity || "—", item["unit"].presence || "—"]
             end
      table(rows, header: true, column_widths: [@pdf.bounds.width - 190, 95, 95])
      @pdf.move_down 12
    end
  end

  # The groups this award covers: all the supplier was asked about, or only the ones awarded to them
  def covered_groups
    @covered_groups ||= @approval.snapshot_groups.values_at(*@offer.awarded_scope).compact
  end

  # Price, currency, proposed lead time and the offer's own conditions
  def terms
    @pdf.start_new_page if @pdf.cursor < 170
    @pdf.text t("labels.terms"), size: 12, style: :bold, color: SLATE
    @pdf.move_down 6
    rows = [
      [t("labels.price"), price_line],
      [t("labels.lead_time"), lead_time_line],
      [t("labels.awarded_on"), I18n.l((@offer.awarded_at || @offer.updated_at).to_date)]
    ]
    labeled_table(rows)
    if @offer.comment.present?
      @pdf.move_down 8
      @pdf.text t("labels.conditions"), size: 10, style: :bold, color: MUTED
      @pdf.text @offer.comment, size: 10
    end
    @pdf.move_down 14
  end

  def price_line
    return "—" if @offer.awarded_amount.blank?

    amount = Item.format_quantity(@offer.awarded_amount, locale: @locale)
    "#{amount} #{@offer.currency.presence || @project.budget_currency}"
  end

  def lead_time_line
    return "—" if @offer.lead_time_days.blank?

    t("labels.lead_time_value", count: @offer.lead_time_days)
  end

  # The buyer's digital hanko: their name and the issue date in a red circle, as on paper
  def buyer_seal
    @pdf.start_new_page if @pdf.cursor < HANKO_BOX + 40
    @pdf.text t("labels.buyer_approval"), size: 10, style: :bold, color: MUTED
    @pdf.move_down 6
    top = @pdf.cursor
    @pdf.bounding_box([0, top], width: HANKO_BOX, height: HANKO_BOX) do
      center = HANKO_BOX / 2.0
      @pdf.stroke_color = HANKO_INK
      @pdf.line_width = 1.5
      @pdf.stroke_circle [center, center + 7], center - 10
      fragment = { text: @project.user.name }
      fragment[:font] = "NotoSansJP" unless japanese? || windows1252?(@project.user.name)
      @pdf.formatted_text_box [fragment], at: [6, HANKO_BOX - 12], width: HANKO_BOX - 12, height: 24,
                                          align: :center, valign: :center, size: 9, style: :bold,
                                          color: HANKO_INK, overflow: :shrink_to_fit
      @pdf.text_box I18n.l(Date.current), at: [0, 14], width: HANKO_BOX,
                                          align: :center, size: 7, color: HANKO_INK
    end
    @pdf.move_cursor_to(top - HANKO_BOX - 10)
  end

  def footer
    @pdf.number_pages "#{t('footer.generated_at', time: I18n.l(Time.current, format: :short))} — <page>/<total>",
                      at: [@pdf.bounds.left, 0], size: 8, color: MUTED
  end

  def rule
    @pdf.stroke_color = SLATE
    @pdf.stroke_horizontal_rule
    @pdf.move_down 12
  end

  # Two-column label/value table where the values may mix scripts (a Japanese name on an EN form)
  def labeled_table(rows)
    data = rows.map { |label, value| [label, value_cell(value)] }
    table(data, column_widths: [140, @pdf.bounds.width - 140]) do |t|
      t.column(0).font_style = :bold
    end
  end

  def value_cell(value)
    return value.to_s if japanese? || windows1252?(value)

    { content: value.to_s, font: "NotoSansJP" }
  end

  def windows1252?(string)
    string.to_s.encode(Encoding::Windows_1252)
    true
  rescue Encoding::UndefinedConversionError
    false
  end

  def table(rows, header: false, column_widths: nil)
    options = { width: @pdf.bounds.width, cell_style: { size: 9, border_color: "D9DDE0" } }
    options[:column_widths] = column_widths if column_widths
    if header
      options[:row_colors] = %w[F2F5F6 FFFFFF]
      options[:cell_style][:header] = true
    end
    @pdf.table(rows, options) do |t|
      t.row(0).font_style = :bold if header
      yield t if block_given?
    end
  end

  def t(key, **)
    I18n.t("purchase_order.#{key}", **)
  end
end
