require "test_helper"

# Naming someone of the conversation with @ tells them directly (a mention notification), and the name shows in bold.
class MentionsTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @ken = create_user(name: "Ken Tanaka", role: :approver)
    @mei = create_user(name: "Mei Approver", role: :approver)
    @project = create_ready_project(user: @buyer)
    @project.submit_for_approval!(approvers: [@ken, @mei], circuit: "parallel")
  end

  def post_message(body, as:)
    @project.project_messages.create!(user: as, body: body)
  end

  test "the person named is told directly, the others get the usual message notification" do
    post_message("@Ken can you check the lead time?", as: @buyer)

    assert Notification.mention.exists?(user: @ken, actor: @buyer, project: @project)
    assert_not Notification.message.exists?(user: @ken)
    assert Notification.message.exists?(user: @mei)
  end

  test "first or full name, any case; another word or the author never counts" do
    message = post_message("thanks @ken tanaka and @Kenji", as: @mei)
    assert_equal [@ken], message.mentioned_users

    assert_empty post_message("email ken@example.com, @Mei", as: @mei).mentioned_users
  end

  test "the conversation page shows the name in bold and who can be named" do
    post_message("@Mei what do you think?", as: @buyer)
    sign_in_as @ken
    get project_activity_path(@project)

    assert_select ".sg-mention", "@Mei"
    assert_select ".sg-caption", /@Aiko and @Mei/
  end

  test "opening a mention goes to the conversation" do
    post_message("@Ken ok?", as: @buyer)
    sign_in_as @ken

    get notification_path(Notification.mention.last)
    assert_redirected_to project_activity_path(@project, anchor: "composer")
  end
end
