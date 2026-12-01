require "test_helper"

# The buyer sees whether a supplier who has not answered at least opened their link.
class LinkOpenedTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @project.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    @supplier = @project.selected_group_suppliers.first.supplier
    @invitation = @approval.rfq_invitations.create!(supplier: @supplier, sent_at: 2.days.ago, user: @buyer)
  end

  test "the first visit of the supplier is remembered, the later ones do not move it" do
    assert_not @invitation.opened?

    get supplier_reply_path(@invitation.reply_token, lang: "en")
    first = @invitation.reload.opened_at
    assert first.present?

    travel 1.hour do
      get supplier_reply_path(@invitation.reply_token, lang: "en")
    end
    assert_equal first.to_i, @invitation.reload.opened_at.to_i
  end

  test "a signed-in person looking at the page is not the supplier opening it" do
    sign_in_as @buyer

    get supplier_reply_path(@invitation.reply_token, lang: "en")

    assert_not @invitation.reload.opened?
  end

  test "a wrong link opens nothing" do
    get supplier_reply_path("a" * 24)

    assert_not @invitation.reload.opened?
  end

  test "the buyer sees who opened the link without answering" do
    @invitation.update_column(:opened_at, 3.hours.ago)
    sign_in_as @buyer

    get approval_rfq_invitations_path(@approval, lang: "en")
    assert_select "p", text: /Link opened about 3 hours ago/

    get approval_rfq_invitation_path(@approval, @supplier, lang: "en")
    assert_select ".badge", text: /Opened the link/
  end

  test "nothing about it once the supplier answered" do
    @invitation.update_column(:opened_at, 3.hours.ago)
    @approval.offers.create!(supplier: @supplier, price: 100)
    sign_in_as @buyer

    get approval_rfq_invitations_path(@approval, lang: "en")
    assert_select "p", text: /Link opened/, count: 0
  end

  test "the wording exists in the three languages" do
    keys = YAML.load_file(Rails.root.join("config/locales/link_opened.en.yml")).dig("en", "link_opened").keys
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/link_opened.#{locale}.yml"))
      assert_equal keys.sort, file.dig(locale, "link_opened").keys.sort, locale
    end
  end
end