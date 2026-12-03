require "test_helper"

# A certificate expired or about to expire on a supplier of an open bidder list: the buyer is told once (bell),
# sees it on the home page (To do), on the supplier's row and before sending the list.
class CertificateAlertsTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @project = create_project(user: @buyer)
    @group = @project.item_groups.create!(title: "Masonry")
    @project.items.update_all(item_group_id: @group.id)
    @supplier = create_supplier(name: "Kanto Bricks")
    @group.group_suppliers.create!(supplier: @supplier, selected: true, source: :search)
  end

  test "the project lists suppliers whose certificates expired or expire soon, worst state first" do
    @supplier.homologations.create!(certificate: "ISO 9001", expires_on: 10.days.from_now.to_date)
    assert_equal({ @supplier => :expiring }, @project.reload.certificate_issues)

    @supplier.homologations.create!(certificate: "JIS", expires_on: 2.days.ago.to_date)
    assert_equal({ @supplier => :expired }, @project.reload.certificate_issues)
  end

  test "the job tells the buyer once, and again only when something new happens" do
    @supplier.homologations.create!(certificate: "ISO 9001", expires_on: 10.days.from_now.to_date)

    assert_difference -> { Notification.certificate_alert.count }, 1 do
      CertificateAlertJob.perform_now
      CertificateAlertJob.perform_now
    end
    Notification.certificate_alert.update_all(read_at: Time.current)
    assert_no_difference(-> { Notification.certificate_alert.count }) { CertificateAlertJob.perform_now }

    travel 11.days do
      assert_difference(-> { Notification.certificate_alert.count }, 1) { CertificateAlertJob.perform_now }
    end
  end

  test "valid certificates, closed or archived projects ask nothing" do
    @supplier.homologations.create!(certificate: "ISO 9001", expires_on: 1.year.from_now.to_date)
    CertificateAlertJob.perform_now
    assert_equal 0, Notification.certificate_alert.count

    @supplier.homologations.create!(certificate: "JIS", expires_on: 2.days.ago.to_date)
    @project.update_columns(archived_at: Time.current)
    CertificateAlertJob.perform_now
    assert_equal 0, Notification.certificate_alert.count
  end

  test "the home page, the supplier row and the send form show it" do
    @supplier.homologations.create!(certificate: "JIS", expires_on: 2.days.ago.to_date)
    sign_in_as @buyer

    get projects_path
    assert_select ".sg-todo-item", /Certificates to check on/

    get project_path(@project)
    assert_select "#group_supplier_#{@group.group_suppliers.first.id} .badge", /expired/i
    assert_select ".sg-checklist", /certificate expired or about to expire/
  end
end
