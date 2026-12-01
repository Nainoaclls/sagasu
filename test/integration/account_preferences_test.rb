require "test_helper"

# What a person chooses for themselves: their language (kept on the account, used in their e-mails) and the
# e-mail copies of their notifications.
class AccountPreferencesTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
    @project = create_ready_project(user: @buyer)
  end

  def with_mail_notifications(enabled)
    original = Rails.configuration.x.mail_notifications
    Rails.configuration.x.mail_notifications = enabled
    yield
  ensure
    Rails.configuration.x.mail_notifications = original
  end

  def submit
    perform_enqueued_jobs { @project.submit_for_approval!(approver: @approver) }
  end

  test "switching the language is kept on the account" do
    sign_in_as @buyer

    get locale_path("fr")

    assert_equal "fr", @buyer.reload.locale
  end

  test "switching the language when signed out only sets the cookie" do
    get locale_path("ja")

    assert_response :redirect
    assert_equal "ja", cookies[:locale]
  end

  test "the saved language follows the person to a device with no cookie" do
    @buyer.update!(locale: "fr")

    sign_in_as @buyer # a fresh session: no language cookie yet
    get projects_path

    assert_select "html[lang=fr]"
  end

  test "the saved language wins over a stale cookie, and the switcher changes both" do
    @buyer.update!(locale: "fr")
    sign_in_as @buyer
    get locale_path("ja")

    get projects_path
    assert_select "html[lang=ja]"
    assert_equal "ja", @buyer.reload.locale
  end

  test "someone with no saved language follows the cookie, then English" do
    sign_in_as @buyer
    get projects_path
    assert_select "html[lang=en]"

    get locale_path("fr")
    @buyer.update_column(:locale, nil)
    get projects_path
    assert_select "html[lang=fr]"
  end

  test "the account page offers the language and the e-mail copies, and saves them" do
    sign_in_as @buyer
    get edit_user_registration_path

    assert_select "select[name='user[locale]'] option[value=fr]", text: "Français"
    assert_select "input[type=checkbox][name='user[email_notifications]'][checked]"

    patch user_registration_path, params: { user: { locale: "ja", email_notifications: "0", current_password: "sagasu123" } }

    @buyer.reload
    assert_equal "ja", @buyer.locale
    assert_not @buyer.email_notifications?
  end

  test "an unknown language is refused" do
    sign_in_as @buyer

    patch user_registration_path, params: { user: { locale: "xx", current_password: "sagasu123" } }

    assert_nil @buyer.reload.locale
  end

  test "an e-mail is written in the language of the person it goes to" do
    @approver.update!(locale: "fr")

    with_mail_notifications(true) { submit }

    mail = ActionMailer::Base.deliveries.last
    assert_equal [@approver.email], mail.to
    assert_match(/vous a envoyé/, mail.subject)
    assert_includes mail.text_part&.body.to_s.presence || mail.body.to_s, "Ouvrir"
  end

  test "without a saved language the e-mail is in English" do
    with_mail_notifications(true) { submit }

    assert_equal "Aiko Buyer sent you “Test project” for approval", ActionMailer::Base.deliveries.last.subject
  end

  test "someone who turned the copies off gets no e-mail, but still the bell" do
    @approver.update!(email_notifications: false)

    assert_no_emails do
      with_mail_notifications(true) { submit }
    end

    assert_equal 1, @approver.notifications.unread.count
  end

  test "the copies are on for everyone by default" do
    assert create_user.email_notifications?
  end

  test "the wording exists in the three languages" do
    keys = YAML.load_file(Rails.root.join("config/locales/account_preferences.en.yml")).dig("en", "account_preferences").keys
    %w[fr ja].each do |locale|
      file = YAML.load_file(Rails.root.join("config/locales/account_preferences.#{locale}.yml")).dig(locale, "account_preferences")
      assert_equal keys.sort, file.keys.sort, locale
    end
  end
end