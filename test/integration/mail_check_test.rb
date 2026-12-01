require "test_helper"
require "rake"

# Checking that Sagasu's e-mail works: the subject of the invitation, and the sagasu:mail_test task.
class MailCheckTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @project.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @supplier = @project.selected_group_suppliers.first.supplier
  end

  def builder(locale)
    RfqInvitationBuilder.new(approval: @approval, supplier: @supplier, locale: locale)
  end

  test "without a reference of its own, the subject does not say the same word twice" do
    assert_nil @project.erp_rfq.presence

    assert_equal "Request for quotation — Test project", builder("en").subject
    assert_equal "Appel d'offres — Test project", builder("fr").subject
    assert_equal "見積依頼 — Test project", builder("ja").subject
    assert_equal "Reminder: request for quotation — Test project", builder("en").reminder_subject
    assert_equal "【再送】見積依頼 — Test project", builder("ja").reminder_subject
  end

  test "with the project's reference, the subject carries it" do
    @project.update_columns(erp_rfq: "RFQ-2026-014")

    assert_equal "Request for quotation RFQ-2026-014 — Test project", builder("en").subject
    assert_equal "【再送】見積依頼 RFQ-2026-014 — Test project", builder("ja").reminder_subject
  end

  test "the test message says what it is and who sent it" do
    mail = SmtpTestMailer.check("someone@example.test")

    assert_equal ["someone@example.test"], mail.to
    assert_equal "Sagasu — e-mail test", mail.subject
    assert_includes mail.body.to_s, "Sagasu can send e-mail"
    assert_includes mail.body.to_s, ApplicationMailer.default[:from]
  end

  test "the task refuses, with the reason, when SMTP is not set up" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("sagasu:mail_test")
    task = Rake::Task["sagasu:mail_test"]
    task.reenable
    ENV["TO"] = "someone@example.test"

    output = capture_io { assert_raises(SystemExit) { task.invoke } }.first

    assert_match(/Delivery:\s+test/, output)
    assert_empty ActionMailer::Base.deliveries.select { |mail| mail.subject == "Sagasu — e-mail test" }
  ensure
    ENV.delete("TO")
    task&.reenable
  end

  test "the task asks for an address" do
    Rails.application.load_tasks unless Rake::Task.task_defined?("sagasu:mail_test")
    task = Rake::Task["sagasu:mail_test"]
    task.reenable
    ENV.delete("TO")

    _out, err = capture_io { assert_raises(SystemExit) { task.invoke } }

    assert_match(%r{Usage: bin/rails sagasu:mail_test TO=}, err)
    task.reenable
  end
end
