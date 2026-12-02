require "test_helper"

class ProjectDossierTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approvers = [create_user(role: "approver", name: "Kenji Tanaka"),
                  create_user(role: "approver", name: "佐藤 一郎")]
    @project = create_ready_project(user: @buyer)
    @approval = @project.submit_for_approval!(approvers: @approvers, circuit: "parallel")
    @approvers.each { |approver| @approval.decide_step!(approver: approver, decision: :approved) }
    supplier = @project.selected_group_suppliers.first.supplier
    @approval.offers.create!(supplier: supplier, price: 480_000, currency: "JPY").award!
    @project.project_messages.create!(user: @buyer, body: "Looks good to me.")
  end

  test "renders a PDF in every UI locale, prices included for the owner" do
    %w[en fr ja es].each do |locale|
      bytes = ProjectDossier.new(@project, include_prices: true, locale: locale).render
      assert bytes.start_with?("%PDF"), "#{locale} should render a PDF"
      assert bytes.bytesize > 2_000, "#{locale} dossier should cover several sections"
    end
  end

  # The approver's copy: same dossier, amounts left out
  test "renders a PDF without prices in every UI locale" do
    %w[en fr ja es].each do |locale|
      bytes = ProjectDossier.new(@project, include_prices: false, locale: locale).render
      assert bytes.start_with?("%PDF"), "#{locale} should render a PDF"
    end
  end

  test "a project without approval, offer or message still renders" do
    project = create_ready_project(user: @buyer)

    assert ProjectDossier.new(project, include_prices: true, locale: :en).render.start_with?("%PDF")
  end

  test "the filename carries the project id and the locale" do
    dossier = ProjectDossier.new(@project, include_prices: true, locale: :ja)
    assert_equal "sagasu-dossier-#{@project.id}-ja.pdf", dossier.filename
  end
end
