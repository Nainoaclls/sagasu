require "test_helper"

# A message in the conversation reaches the other people of the project through the bell: one unread
# notification per person and project, and opening the conversation reads it.
class MessageNotificationsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @kenji = create_user(role: "approver", name: "Kenji Approver")
    @marie = create_user(role: "approver", name: "Marie Approver")
    @project = create_ready_project(user: @buyer)
    @project.submit_for_approval!(approvers: [@kenji, @marie], circuit: "parallel")
  end

  def post_message(user, text)
    sign_in_as user
    post project_project_messages_path(@project), params: { project_message: { body: text } }
  end

  def message_notifications(user)
    user.notifications.message.where(project: @project)
  end

  test "the others are notified, the author is not" do
    post_message @buyer, "Can you review this today?"

    assert_equal 1, message_notifications(@kenji).count
    assert_equal 1, message_notifications(@marie).count
    assert_equal 0, message_notifications(@buyer).count
    assert_equal @buyer, message_notifications(@kenji).first.actor
  end

  test "an approver's reply reaches the buyer and the other approver" do
    post_message @kenji, "Looks good to me"

    assert_equal 1, message_notifications(@buyer).count
    assert_equal 1, message_notifications(@marie).count
    assert_equal 0, message_notifications(@kenji).count
  end

  test "messages in a burst stay one unread notification, naming the latest author" do
    post_message @buyer, "First"
    post_message @buyer, "Second"
    post_message @kenji, "Third"

    assert_equal 1, message_notifications(@marie).count
    assert_equal @kenji, message_notifications(@marie).first.actor
    assert_equal 1, message_notifications(@buyer).count
  end

  test "once read, the next message notifies again" do
    post_message @buyer, "First"
    message_notifications(@kenji).first.mark_read!
    post_message @buyer, "Second"

    assert_equal 2, message_notifications(@kenji).count
    assert_equal 1, message_notifications(@kenji).unread.count
  end

  test "a withdrawn submission's approvers are no longer in the conversation" do
    @project.latest_approval.withdraw!
    @project.notifications.destroy_all

    post_message @buyer, "Back to drafting"

    assert_equal 0, message_notifications(@kenji).count
    assert_equal [@buyer.id], @project.reload.conversation_participants.pluck(:id)
  end

  test "the bell page tells it, and opening the notification goes to the conversation, read" do
    post_message @buyer, "Can you review this today?"
    sign_in_as @kenji

    get notifications_path
    assert_select ".sg-notifications li", text: /Aiko Buyer wrote in the conversation of “#{@project.title}”/

    notification = message_notifications(@kenji).first
    get notification_path(notification)
    assert_redirected_to project_activity_path(@project, anchor: "composer")
    assert notification.reload.read?
  end

  test "opening the conversation reads its message notifications by itself" do
    post_message @buyer, "Can you review this today?"
    sign_in_as @kenji
    assert_equal 1, message_notifications(@kenji).unread.count

    get project_activity_path(@project)

    assert_equal 0, message_notifications(@kenji).unread.count
    assert_equal 1, @kenji.notifications.unread.count, "the submission he must decide on stays unread"
  end

  test "Sagasu's answer goes to whoever asked, with its own wording" do
    perform_enqueued_jobs { post_message @buyer, "@sagasu where are we?" }

    answer = message_notifications(@buyer).first
    assert_nil answer.actor
    assert_equal "message_bot", answer.message_key

    sign_in_as @buyer
    get notifications_path
    assert_select ".sg-notifications li", text: /Sagasu answered your question on/
  end

  test "the texts are translated" do
    post_message @buyer, "Can you review this today?"
    sign_in_as @kenji

    get locale_path("fr")
    get notifications_path
    assert_select ".sg-notifications li", text: /a écrit dans la conversation/

    get locale_path("ja")
    get notifications_path
    assert_select ".sg-notifications li", text: /のやり取りに書き込みました/
  end

  test "the e-mail copy uses the same wording" do
    post_message @buyer, "Can you review this today?"
    mail = NotificationMailer.with(notification: message_notifications(@kenji).first).notification

    assert_includes mail.subject, "wrote in the conversation"
  end
end
