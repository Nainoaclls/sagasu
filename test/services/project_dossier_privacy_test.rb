require "test_helper"

# What an approver's copy of the dossier must not carry, checked in the PDF itself (streams left
# uncompressed for the length of the test so the text can be searched).
class ProjectDossierPrivacyTest < ActiveSupport::TestCase
  MARKER = "XYZCONDITIONMARKER".freeze

  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Tanaka")
    @project = create_ready_project(user: @buyer)
    @approval = @project.submit_for_approval!(approver: @approver)
    @approval.decide!(decision: :approved)
    supplier = @project.selected_group_suppliers.first.supplier
    @approval.offers.create!(supplier: supplier, price: 480_000, currency: "JPY", lead_time_days: 9,
                             comment: MARKER).award!
  end

  # The dossier built with uncompressed streams, as the text its Latin lines show: Prawn writes each line
  # as hex pieces in a TJ array, so the pieces are decoded and joined (Japanese glyphs stay unreadable,
  # which is fine: the markers here are plain ASCII). Starts with the PDF header, like the real thing.
  def readable(include_prices:)
    original = Prawn::Document.method(:new)
    plain = ->(*args, **options, &block) { original.call(*args, **options.merge(compress: false), &block) }
    bytes = with_class_methods(Prawn::Document, new: plain) do
      ProjectDossier.new(@project.reload, include_prices: include_prices, locale: :en).render
    end
    lines = bytes.b.scan(/\[(.*?)\]\s*TJ/m).map do |(array)|
      array.scan(/<([0-9a-f]+)>/i).flatten.map { |hex| [hex].pack("H*") }.join
    end
    "#{bytes.byteslice(0, 8)}\n#{lines.join("\n")}".b
  end

  test "the owner's copy carries the offers and their conditions" do
    assert_includes readable(include_prices: true), MARKER
  end

  test "an approver's copy has no offers section at all" do
    pdf = readable(include_prices: false)

    assert_not_includes pdf, MARKER
    assert_not_includes pdf, "480"
    assert_includes pdf, "Aiko Buyer", "the rest of the dossier is there"
  end

  test "Sagasu's answers in the Conversation do not break the dossier" do
    @project.project_messages.create!(user: @buyer, body: "Where are we?")
    @project.project_messages.create!(bot: true, body: "Everything is approved.")

    pdf = readable(include_prices: true)

    assert pdf.start_with?("%PDF")
    assert_includes pdf, "Sagasu"
  end

  test "the purchase order of an offer awarded without a date still renders" do
    offer = @approval.offers.first
    offer.update_columns(awarded_at: nil)

    assert PurchaseOrderDocument.new(offer.reload, locale: :en).render.start_with?("%PDF")
  end
end
