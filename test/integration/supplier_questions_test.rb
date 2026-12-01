require "test_helper"

# A supplier asks from their reply page; the buyer answers once and chooses whether everyone reads the answer.
class SupplierQuestionsTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @alpha = @project.selected_group_suppliers.first.supplier
    @alpha.update!(name: "Alpha Bricks")
    @beta = create_supplier(name: "Beta Bricks")
    @project.item_groups.first.group_suppliers.create!(supplier: @beta, selected: true)
    @project.reload.submit_for_approval!(approver: @approver)
    @approval = @project.latest_approval
    @approval.decide!(decision: :approved)
    @alpha_link = @approval.rfq_invitations.create!(supplier: @alpha, sent_at: 1.day.ago).reply_token
    @beta_link = @approval.rfq_invitations.create!(supplier: @beta, sent_at: 1.day.ago).reply_token
  end

  def ask(token, body)
    post supplier_reply_questions_path(token, lang: "en"), params: { question: { body: body } }
  end

  def answer(question, text, shared: "1")
    patch approval_supplier_question_path(@approval, question), params: { supplier_question: { answer: text, shared: shared } }
  end

  test "a supplier asks, the question is kept and the buyer is told" do
    assert_difference [-> { SupplierQuestion.count }, -> { @buyer.notifications.supplier_question.count }], 1 do
      ask(@alpha_link, "Does the price include delivery?")
    end

    question = SupplierQuestion.sole
    assert_equal [@alpha, "Does the price include delivery?", false], [question.supplier, question.body, question.answered?]
    assert_redirected_to supplier_reply_path(@alpha_link, lang: "en")
    assert_match(/question was sent/, flash[:notice])
    assert_equal "A supplier asked a question on “Test project”", I18n.t("notifications.messages.supplier_question", project: "Test project")
  end

  test "the page shows the question as waiting for its author" do
    ask(@alpha_link, "Does the price include delivery?")

    get supplier_reply_path(@alpha_link, lang: "en")

    assert_select "#questions", text: /Does the price include delivery\?.*Your question.*Waiting for the buyer/m
    assert_select "#questions form[action=?]", supplier_reply_questions_path(@alpha_link, lang: "en")
  end

  test "an empty question, a too long one and too many are refused" do
    assert_no_difference "SupplierQuestion.count" do
      ask(@alpha_link, "  ")
      ask(@alpha_link, "x" * 1_001)
    end
    assert_response :redirect

    SupplierQuestion::MAX_PER_SUPPLIER.times { |n| ask(@alpha_link, "Question #{n}") }
    assert_equal SupplierQuestion::MAX_PER_SUPPLIER, SupplierQuestion.count
    ask(@alpha_link, "One too many")
    assert_equal SupplierQuestion::MAX_PER_SUPPLIER, SupplierQuestion.count
    assert_match(/You can ask 10 questions/, flash[:alert])

    get supplier_reply_path(@alpha_link, lang: "en")
    assert_select "#questions form", count: 0
  end

  test "no question once the supplier's groups are awarded" do
    @approval.offers.create!(supplier: @beta, price: 100_000, currency: "JPY").award!

    assert_no_difference "SupplierQuestion.count" do
      ask(@alpha_link, "Too late?")
    end
  end

  test "a wrong link asks nothing" do
    post supplier_reply_questions_path("a" * 24), params: { question: { body: "Hello" } }

    assert_response :not_found
    assert_equal 0, SupplierQuestion.count
  end

  test "the buyer sees who asked and how many wait" do
    ask(@alpha_link, "Does the price include delivery?")
    sign_in_as @buyer

    get approval_rfq_invitations_path(@approval, lang: "en")

    assert_select "#supplier-questions", text: /Alpha Bricks.*Does the price include delivery\?/m
    assert_select "#supplier-questions .badge", text: /1 to answer/
    assert_select "#supplier-questions form[action=?]", approval_supplier_question_path(@approval, SupplierQuestion.sole)
  end

  test "an answer shared with everyone is read by the other suppliers, without who asked" do
    ask(@alpha_link, "Does the price include delivery?")
    sign_in_as @buyer
    answer(SupplierQuestion.sole, "Yes, delivered to site.", shared: "1")
    assert_match(/Every supplier invited can read it/, flash[:notice])
    delete destroy_user_session_path

    get supplier_reply_path(@beta_link, lang: "en")

    assert_select "#questions", text: /Does the price include delivery\?.*Yes, delivered to site\./m
    assert_select "#questions .badge", text: /Your question/, count: 0
    assert_no_match(/Alpha Bricks/, css_select("#questions").text)

    get supplier_reply_path(@alpha_link, lang: "en")
    assert_select "#questions .badge", text: /Your question/
    assert_select "#questions", text: /Yes, delivered to site\./
  end

  test "a private answer is for the one who asked, and a question waiting is for nobody else" do
    ask(@alpha_link, "Can we deliver in January?")
    ask(@beta_link, "Is a PDF quote enough?")
    sign_in_as @buyer
    answer(SupplierQuestion.find_by!(supplier: @alpha), "Yes, January is fine.", shared: "0")
    assert_match(/Only the supplier who asked/, flash[:notice])
    delete destroy_user_session_path

    get supplier_reply_path(@beta_link, lang: "en")
    assert_no_match(/January/, response.body)
    assert_select "#questions", text: /Is a PDF quote enough\?.*Waiting for the buyer/m

    get supplier_reply_path(@alpha_link, lang: "en")
    assert_select "#questions", text: /Yes, January is fine\..*only for you/m
    assert_no_match(/PDF quote/, css_select("#questions").text)
  end

  test "only the buyer answers, and an answer is not empty" do
    ask(@alpha_link, "Question?")
    question = SupplierQuestion.sole

    [@approver, create_user(name: "Stranger")].each do |user|
      sign_in_as user
      answer(question, "Hacked")
      assert_not question.reload.answered?
    end

    sign_in_as @buyer
    answer(question, "   ")
    assert_not question.reload.answered?
    assert_match(/Write an answer first/, flash[:alert])

    answer(question, "Fine.")
    assert question.reload.answered?
    assert_equal [@buyer, "Fine."], [question.answered_by, question.answer]
  end

  test "questions come in bursts: one unread notification, which opens the invitations page" do
    ask(@alpha_link, "First?")
    ask(@beta_link, "Second?")

    assert_equal 1, @buyer.notifications.unread.supplier_question.count

    sign_in_as @buyer
    get notification_path(@buyer.notifications.supplier_question.sole)
    assert_redirected_to approval_rfq_invitations_path(@approval)
  end

  test "a page with no question says so, and offers to ask" do
    get supplier_reply_path(@beta_link, lang: "en")

    assert_select "#questions", text: /No question yet/
    assert_select "#questions textarea[name='question[body]']"
  end

  test "the wording exists in the three languages" do
    paths = { "supplier_questions" => %w[supplier_questions], "supplier_reply" => %w[supplier_reply questions] }
    en = YAML.load_file(Rails.root.join("config/locales/supplier_questions.en.yml")).fetch("en")
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/supplier_questions.#{locale}.yml")).fetch(locale)
      paths.each_value do |path|
        assert_equal en.dig(*path).keys.sort, file.dig(*path).keys.sort, "#{locale} #{path.join('.')}"
      end
      assert_equal en.dig("notifications", "messages").keys, file.dig("notifications", "messages").keys
      assert I18n.exists?("activerecord.errors.models.supplier_question.attributes.base.too_many", locale), locale
    end
  end
end