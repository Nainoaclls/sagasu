# Builds the RFQ invitation email for one supplier from an approval's frozen snapshot:
# only the groups where that supplier appears, with the quantities as they were at
# submission time — never the current (editable) project data. Plain rendering, no AI.
class RfqInvitationBuilder
  # Raised when the supplier is on none of the snapshot groups: no list, no email.
  class MissingMaterialList < StandardError; end

  # The languages an invitation can be written in (the texts live in the rfq_invitations locales)
  LANGUAGES = %w[ja en fr es].freeze

  # The supplier's own language: Japanese in Japan, Spanish in Spain and Latin America, French in France and
  # Belgium, English everywhere else (see Country)
  def self.default_language(supplier)
    Country.language_of(supplier.country)
  end

  # locale: the language of the text; nil follows the current language at the time the text is built
  # reply_url: the supplier's private reply page; when given, the texts end with a line pointing to it
  def initialize(approval:, supplier:, locale: nil, reply_url: nil)
    @approval = approval
    @supplier = supplier
    @locale = locale
    @reply_url = reply_url
  end

  def rfq_reference
    approval.project.erp_rfq.presence || I18n.t("rfq_invitations.default_reference", locale: locale)
  end

  def project_title
    approval.snapshot["title"].presence || approval.project.title
  end

  def buyer_name
    approval.snapshot["buyer"].presence || approval.project.user.name
  end

  # The snapshot groups this supplier belongs to (each with its frozen items)
  def groups
    @groups ||= approval.snapshot_groups.select do |group|
      Array(group["suppliers"]).any? { |entry| entry["id"] == supplier.id }
    end
  end

  # One line per item: "- description — quantity unit". Mandatory in the body.
  def material_list
    groups.flat_map do |group|
      Array(group["items"]).map do |item|
        quantity = Item.format_quantity(item["quantity"], locale: locale)
        "- #{item['description']} — #{[quantity, item['unit']].compact_blank.join(' ')}"
      end
    end.join("\n")
  end

  def subject
    subject_line("rfq_invitations.subject")
  end

  def body
    list = material_list
    raise MissingMaterialList, "supplier ##{supplier.id} is on no group of approval ##{approval.id}" if list.blank?

    with_reply_line(I18n.t("rfq_invitations.body", locale: locale, supplier_name: supplier.name,
                                                   rfq_reference: rfq_reference, project_title: project_title,
                                                   material_list: list, buyer_name: buyer_name))
  end

  # The frozen material lines, one per item, without the bullet (the supplier's reply page lists them)
  def material_lines
    material_list.split("\n").map { |line| line.delete_prefix("- ") }
  end

  # The follow-up for a supplier who has not answered: same language rules as the invitation
  def reminder_subject
    subject_line("rfq_invitations.reminder_subject")
  end

  def reminder_body(due_on: nil)
    key = due_on ? "reminder_body_due" : "reminder_body"
    due_date = I18n.l(due_on, format: :long, locale: locale) if due_on
    with_reply_line(I18n.t("rfq_invitations.#{key}", locale: locale, supplier_name: supplier.name,
                                                     rfq_reference: rfq_reference, project_title: project_title,
                                                     buyer_name: buyer_name, due_date: due_date))
  end

  private

  attr_reader :approval, :supplier, :reply_url

  # "Request for quotation ERP-12 — Title". Without a reference of its own the subject says nothing in its place
  # (the generic word would repeat what the subject already says: "見積依頼 見積依頼 — …").
  def subject_line(key)
    reference = approval.project.erp_rfq.presence.to_s
    I18n.t(key, locale: locale, rfq_reference: reference, project_title: project_title).squish.sub(/\s+—/, " —")
  end

  def with_reply_line(text)
    return text if reply_url.blank?

    [text.rstrip, I18n.t("rfq_invitations.reply_line", locale: locale, url: reply_url)].join("\n\n")
  end

  def locale
    @locale || I18n.locale
  end
end
