# The full project dossier (PDF), generated on the fly — no AI involved: cover page, the approval
# circuit with its decisions and digital hankos, the frozen bidder list, the received offers and the
# award, the timeline (AI run metadata only, never prompts or outputs) and the conversation messages.
# Prices are the owner's: with include_prices: false (an approver's copy) the amounts are left out.
class ProjectDossier
  PAGE_SIZE = "A4".freeze
  JP_FONT_PATH = Rails.root.join("app/assets/fonts/NotoSansJP.ttf").to_s
  INK = "1E2F36".freeze
  SLATE = "326273".freeze
  MUTED = "6B7A80".freeze
  TANGERINE = "E39774".freeze
  HANKO_INK = "C0392B".freeze
  HANKO_ROW = 84

  def initialize(project, include_prices:, locale: I18n.locale)
    @project = project
    @include_prices = include_prices
    @locale = locale.to_s.presence_in(%w[en fr ja es]) || "en"
  end

  def render
    I18n.with_locale(@locale) { build.render }
  end

  def filename
    "sagasu-dossier-#{@project.id}-#{@locale}.pdf"
  end

  private

  def build
    Prawn::Fonts::AFM.hide_m17n_warning = true
    Prawn::Document.new(page_size: PAGE_SIZE, margin: 50, info: pdf_info).tap do |pdf|
      @pdf = pdf
      setup_fonts
      cover_page
      approval_sections
      offers_section
      timeline_section
      messages_section
      footer
    end
  end

  def pdf_info
    { Title: "#{t('title')} — #{@project.title}", Author: "Sagasu", CreationDate: Time.current }
  end

  # Japanese text needs the bundled TTF; English, French and Spanish stay on the built-in Helvetica, but the
  # TTF is registered everywhere so a Japanese name still prints on an EN/FR dossier.
  def setup_fonts
    @pdf.font_families.update(
      "NotoSansJP" => { normal: JP_FONT_PATH, bold: JP_FONT_PATH, italic: JP_FONT_PATH }
    )
    @pdf.font("NotoSansJP") if japanese?
  end

  def japanese?
    @locale == "ja"
  end

  def cover_page
    @pdf.text "Sagasu", size: 12, color: MUTED
    @pdf.move_down 30
    @pdf.text t("title"), size: 26, style: :bold, color: SLATE
    @pdf.move_down 6
    mixed_text(@project.title, size: 16, color: INK)
    @pdf.move_down 8
    mixed_text(t("status.#{@project.status}"), size: 11, color: TANGERINE, style: :bold)
    @pdf.move_down 24

    rows = [
      [t("labels.client"), @project.client_name.presence || "—"],
      [t("labels.area"), @project.client_area.presence || "—"],
      [t("labels.budget"), budget_line],
      [t("labels.buyer"), @project.user.name],
      [t("labels.generated_on"), I18n.l(Time.current, format: :long)]
    ]
    labeled_table(rows)
    return if @include_prices

    @pdf.move_down 16
    @pdf.text t("prices_hidden"), size: 9, color: MUTED
  end

  def budget_line
    return "—" unless @project.budget_amount

    amount = Item.format_quantity(@project.budget_amount, locale: @locale)
    "#{amount} #{@project.budget_currency}"
  end

  # Every submission of the project: its circuit, its steps with decisions and dates, and one
  # digital hanko per decided step; then the bidder list as frozen in its snapshot.
  def approval_sections
    @project.approvals.order(:created_at).each do |approval|
      @pdf.start_new_page
      @pdf.text "#{t('approval.heading')} ##{approval.id}", size: 16, style: :bold, color: SLATE
      @pdf.move_down 4
      mixed_text("#{t("approval.circuit.#{approval.circuit}")} — #{t("approval.status.#{approval.status}")}",
                 size: 10, color: MUTED)
      @pdf.move_down 10

      step_lines(approval)
      step_seals(approval)
      bidder_list(approval)
    end
  end

  def step_lines(approval)
    approval.steps.includes(:approver).each do |step|
      line = "#{step.approver.name} — #{t("approval.steps.#{step.status}")}"
      line += ", #{I18n.l(step.decided_at, format: :long)}" if step.decided_at?
      mixed_text(line, size: 10)
      mixed_text("“#{step.comment}”", size: 10, color: INK) if step.comment.present?
    end
    @pdf.move_down 8
  end

  # The bidders and materials exactly as frozen at submission time
  def bidder_list(approval)
    @pdf.move_down 4
    @pdf.text t("approval.bidder_list"), size: 12, style: :bold, color: SLATE
    @pdf.move_down 6
    approval.snapshot_groups.each do |group|
      rows = Array(group["suppliers"]).map { |supplier| [supplier["name"]] }
      next if rows.empty?

      mixed_text(group["title"], size: 10, style: :bold, color: MUTED)
      table(rows, column_widths: [@pdf.bounds.width])
      @pdf.move_down 6
    end
  end

  # The received offers and the award belong to the owner, like on the comparison page: an approver's copy
  # has no such section (a lead time or a condition may carry the price, and the comparison hides all of it).
  def offers_section
    return unless @include_prices

    approvals = @project.approvals.includes(offers: :supplier).order(:created_at)
    return if approvals.none? { |approval| approval.offers.any? }

    @pdf.start_new_page
    @pdf.text t("offers.heading"), size: 16, style: :bold, color: SLATE
    @pdf.move_down 10
    approvals.each do |approval|
      next if approval.offers.empty?

      table(offer_rows(approval), header: true)
      @pdf.move_down 10
    end
  end

  def offer_rows(approval)
    header = [t("offers.columns.supplier")]
    header << t("offers.columns.price") << t("offers.columns.currency") if @include_prices
    header += [t("offers.columns.lead_time"), t("offers.columns.status"), t("offers.columns.conditions")]
    rows = approval.offers.map do |offer|
      row = [offer.supplier.name]
      if @include_prices
        row << (offer.price ? Item.format_quantity(offer.price, locale: @locale) : "—")
        row << offer.currency.presence.to_s
      end
      row += [offer.lead_time_days ? t("offers.lead_time_value", count: offer.lead_time_days) : "—",
              offer.awarded? ? t("offers.awarded") : "—", offer.comment.presence || "—"]
      row
    end
    [header] + rows
  end

  # The project history as on the Conversation page: what happened, who did it, when — AI runs show
  # what ran and how it ended, never the prompt or output; messages get their own section below.
  def timeline_section
    @pdf.start_new_page
    @pdf.text t("timeline.heading"), size: 16, style: :bold, color: SLATE
    @pdf.move_down 10
    ProjectTimeline.new(@project).events.each do |event|
      next if event.kind == :message

      mixed_text("#{I18n.l(event.at, format: :short)} — #{event_text(event)}", size: 9)
      mixed_text("“#{event.comment}”", size: 9, color: MUTED) if event.comment.present?
    end
  end

  # Same wording as the Conversation feed (project_activities translations), so the dossier and the
  # page tell the history the same way.
  def event_text(event)
    key = event.kind == :suggestion && event.group_title.blank? ? "suggestion_no_group" : event.kind
    text = I18n.t("project_activities.events.#{key}", actor: event.actor_name, group: event.group_title,
                                                      approver: event.approver_name,
                                                      supplier: event.supplier_name)
    text += " (#{I18n.t("project_activities.ai_status.#{event.ai_status}")})" if event.ai_status
    text
  end

  def messages_section
    messages = @project.project_messages.includes(:user).order(:created_at)
    return if messages.empty?

    @pdf.start_new_page
    @pdf.text t("messages.heading"), size: 16, style: :bold, color: SLATE
    @pdf.move_down 10
    messages.each do |message|
      mixed_text("#{message.author_name}, #{I18n.l(message.created_at, format: :short)}",
                 size: 9, style: :bold, color: MUTED)
      mixed_text(message.body, size: 10)
      @pdf.move_down 6
    end
  end

  # One digital hanko per decided step: the approver's name and decision date in a red circle.
  def step_seals(approval)
    # Decided and not skipped (two where.not: one call with both keys would let undecided steps in)
    steps = approval.steps.where.not(decided_at: nil).where.not(status: "skipped").includes(:approver).to_a
    return if steps.empty?

    @pdf.move_down 4
    top = @pdf.cursor
    per_row = [(@pdf.bounds.width / HANKO_ROW).floor, 1].max
    steps.each_with_index do |step, index|
      row, col = index.divmod(per_row)
      hanko(step, col * HANKO_ROW, top - (row * HANKO_ROW), HANKO_ROW - 16)
    end
    rows = (steps.size / per_row.to_f).ceil
    @pdf.move_cursor_to(top - (rows * HANKO_ROW) + 14)
    @pdf.move_down 6
  end

  def hanko(step, left, top, box)
    @pdf.bounding_box([left, top], width: box, height: box) do
      center = box / 2.0
      @pdf.stroke_color = HANKO_INK
      @pdf.line_width = 1.5
      @pdf.stroke_circle [center, center + 7], center - 10
      fragment = { text: step.approver.name }
      fragment[:font] = "NotoSansJP" unless japanese? || windows1252?(step.approver.name)
      @pdf.formatted_text_box [fragment], at: [6, box - 12], width: box - 12, height: 24,
                                          align: :center, valign: :center, size: 9, style: :bold,
                                          color: HANKO_INK, overflow: :shrink_to_fit
      @pdf.text_box I18n.l(step.decided_at.to_date), at: [0, 14], width: box,
                                                     align: :center, size: 7, color: HANKO_INK
    end
  end

  def footer
    @pdf.number_pages "#{t('footer.generated_at', time: I18n.l(Time.current, format: :short))} — <page>/<total>",
                      at: [@pdf.bounds.left, 0], size: 8, color: MUTED
  end

  # Two-column label/value table where the values may mix scripts (a Japanese name on an EN dossier)
  def labeled_table(rows)
    table(rows, column_widths: [140, @pdf.bounds.width - 140]) do |t|
      t.column(0).font_style = :bold
    end
  end

  # A line whose parts may mix scripts: Helvetica (EN/FR dossiers) cannot print Japanese, so only
  # the offending fragments switch to NotoSansJP (a whole-line switch breaks Prawn's cursor advance).
  def mixed_text(*parts, **)
    fragments = parts.flatten.compact.map do |part|
      japanese? || windows1252?(part) ? { text: part.to_s } : { text: part.to_s, font: "NotoSansJP" }
    end
    @pdf.formatted_text(fragments, **)
  end

  def windows1252?(string)
    string.to_s.encode(Encoding::Windows_1252)
    true
  rescue Encoding::UndefinedConversionError
    false
  end

  # Per-cell font settings are ignored by Prawn's table rendering: when one cell holds Japanese,
  # the whole table is drawn under NotoSansJP instead.
  def table(rows, header: false, column_widths: nil)
    options = { width: @pdf.bounds.width, cell_style: { size: 9, border_color: "D9DDE0" } }
    options[:column_widths] = column_widths if column_widths
    if header
      options[:row_colors] = %w[F2F5F6 FFFFFF]
      options[:cell_style][:header] = true
    end
    render = lambda do
      @pdf.table(rows, options) do |t|
        t.row(0).font_style = :bold if header
        yield t if block_given?
      end
    end
    needs_japanese_font?(rows) ? @pdf.font("NotoSansJP") { render.call } : render.call
  end

  def needs_japanese_font?(rows)
    !japanese? && rows.flatten.any? { |cell| !windows1252?(cell.is_a?(Hash) ? cell[:content] : cell) }
  end

  def t(key, **)
    I18n.t("project_dossier.#{key}", **)
  end
end
