require "test_helper"
require "csv"

# The placed order as a CSV for the ERP: one line per material, fixed headers, amounts never counted twice.
class OrderExportTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @project = create_ready_project(user: @buyer)
    @project.update!(erp_rfq: "RFQ-2026-118")
    @approval = @project.submit_for_approval!(approver: create_user(role: "approver"))
    @approval.decide!(decision: "approved")
    @supplier = @project.item_groups.first.group_suppliers.first.supplier
    @approval.offers.create!(supplier: @supplier, price: 750_000, currency: "JPY", lead_time_days: 14,
                             awarded: true, awarded_at: Time.current)
    @project.update_columns(closed_at: Time.zone.local(2026, 12, 1, 10))
    sign_in_as @buyer
  end

  def csv_rows
    CSV.parse(response.body.delete_prefix(CsvCells::BOM), headers: true)
  end

  test "one line per material, the group amount and the offer amount once" do
    get order_export_project_path(@project, format: :csv)

    assert_response :success
    assert_match "sagasu-order-rfq-2026-118.csv", response.headers["Content-Disposition"]
    rows = csv_rows
    assert_equal OrderExport::HEADERS, rows.headers
    assert_equal(["Facing bricks", "Mortar mix"], rows.map { |row| row["description"] })
    assert_equal(%w[50000 300], rows.map { |row| row["quantity"] })
    assert_equal(["750000", nil], rows.map { |row| row["group_amount"] })
    assert_equal(["750000", nil], rows.map { |row| row["offer_amount"] })
    assert_equal "2026-12-15", rows.first["promised_on"]
    assert_equal @supplier.name, rows.first["supplier"]
  end

  test "the order panel links to it once the order is placed, and only the owner gets it" do
    get approval_rfq_invitations_path(@approval)
    assert_select "a[href='#{order_export_project_path(@project, format: :csv)}'][target=_blank]"

    sign_in_as @approval.approver
    get order_export_project_path(@project, format: :csv)
    assert_not_equal "text/csv", response.media_type
  end

  test "nothing before the order is placed" do
    @project.update_columns(closed_at: nil)
    get order_export_project_path(@project, format: :csv)

    assert_not_equal "text/csv", response.media_type
  end
end
