require "test_helper"

# The decision date and the supplier answer date as a calendar file.
class CalendarTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
    @project.update!(title: "Shinjuku office, façade works; phase 1")
    @project.submit_for_approval!(approver: @approver, due_on: Date.current + 5)
    @approval = @project.latest_approval
  end

  def lines
    response.body.split("\r\n")
  end

  test "the buyer gets the decision date as an all-day event with a reminder the day before" do
    sign_in_as @buyer

    get calendar_approval_path(@approval, format: :ics)

    assert_response :success
    assert_equal "text/calendar", response.media_type
    assert_match(/attachment; filename="sagasu-dates-#{@approval.id}.ics"/, response.headers["Content-Disposition"])
    assert_equal "BEGIN:VCALENDAR", lines.first
    assert_equal "END:VCALENDAR", lines.last
    assert response.body.end_with?("\r\n")
    assert_includes lines, "DTSTART;VALUE=DATE:#{(Date.current + 5).strftime('%Y%m%d')}"
    assert_includes lines, "DTEND;VALUE=DATE:#{(Date.current + 6).strftime('%Y%m%d')}"
    assert_includes lines, "UID:approval-#{@approval.id}-decision@sagasu"
    assert_includes lines, "TRIGGER:-P1D"
    assert_equal 1, lines.count("BEGIN:VEVENT")
  end

  test "text is escaped, and long lines are folded at 75 bytes" do
    sign_in_as @buyer
    get calendar_approval_path(@approval, format: :ics)

    unfolded = response.body.gsub("\r\n ", "")
    assert_includes unfolded, "SUMMARY:Decision wanted: Shinjuku office\\, façade works\\; phase 1"
    assert lines.all? { |line| line.bytesize <= 75 }, "a line is longer than 75 bytes"
    assert lines.any? { |line| line.start_with?(" ") }, "the long description line is folded"
    assert_includes unfolded, "\\n#{project_url(@project)}"
  end

  test "an approver of the circuit gets it too, but not the supplier answer date" do
    @approval.update!(rfq_due_on: Date.current + 9)
    sign_in_as @approver

    get calendar_approval_path(@approval, format: :ics)

    assert_response :success
    assert_equal 1, lines.count("BEGIN:VEVENT")
    assert_not_includes response.body, "answers@sagasu"
  end

  test "the buyer gets the supplier answer date once the list is approved" do
    @approval.decide!(decision: :approved)
    @approval.update!(rfq_due_on: Date.current + 9)
    sign_in_as @buyer

    get calendar_approval_path(@approval, format: :ics)

    assert_equal 1, lines.count("BEGIN:VEVENT"), "the decision is made: only the answer date remains"
    assert_includes lines, "UID:approval-#{@approval.id}-answers@sagasu"
    assert_includes lines, "DTSTART;VALUE=DATE:#{(Date.current + 9).strftime('%Y%m%d')}"
  end

  test "no date, no file" do
    @approval.update!(decision_due_on: nil)
    sign_in_as @buyer

    get calendar_approval_path(@approval, format: :ics)

    assert_redirected_to project_path(@project)
    assert_match(/no date/, flash[:alert])
  end

  test "someone else cannot get it" do
    sign_in_as create_user(name: "Stranger")
    get calendar_approval_path(@approval, format: :ics)
    assert_not_equal "text/calendar", response.media_type

    sign_in_as create_user(role: "approver", name: "Other Approver")
    get calendar_approval_path(@approval, format: :ics)
    assert_not_equal "text/calendar", response.media_type
  end

  test "the pages link to it" do
    sign_in_as @buyer
    get project_path(@project, locale: nil)
    assert_select "a[href=?]", calendar_approval_path(@approval, format: :ics), text: /Add to calendar/

    sign_in_as @approver
    get project_path(@project, locale: nil)
    assert_select "a[href=?]", calendar_approval_path(@approval, format: :ics)

    @approval.decide_step!(approver: @approver, decision: "approved")
    sign_in_as @buyer
    @approval.update!(rfq_due_on: Date.current + 9)
    get approval_rfq_invitations_path(@approval)
    assert_select "a[href=?]", calendar_approval_path(@approval, format: :ics)
  end

  test "the event is written in the language of the page" do
    sign_in_as @buyer
    get locale_path("fr")

    get calendar_approval_path(@approval, format: :ics)

    assert_includes response.body.gsub("\r\n ", ""), "SUMMARY:Décision attendue"
  end

  test "the wording exists in the three languages" do
    keys = flat(YAML.load_file(Rails.root.join("config/locales/calendar.en.yml")).dig("en", "calendar"))
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/calendar.#{locale}.yml")).dig(locale, "calendar")
      assert_equal keys, flat(file), locale
    end
  end

  def flat(hash, prefix = nil)
    hash.flat_map { |key, value| value.is_a?(Hash) ? flat(value, [prefix, key].compact.join(".")) : [[prefix, key].compact.join(".")] }.sort
  end
end