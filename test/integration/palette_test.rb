require "test_helper"

# Quick search (Ctrl/⌘ + K): a dialog in the bar, and a lazily loaded list of what the user may reach.
class PaletteTest < ActionDispatch::IntegrationTest
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @approver = create_user(role: "approver", name: "Kenji Approver")
  end

  test "the bar holds the dialog with a lazy list and the shortcut" do
    sign_in_as @buyer

    get projects_path

    assert_select ".sg-nav [data-controller=palette][data-action*='keydown@window->palette#shortcut']"
    assert_select ".sg-nav button[aria-keyshortcuts='Control+K Meta+K']"
    assert_select ".sg-nav dialog.sg-palette input[type=search]"
    assert_select ".sg-nav dialog turbo-frame#palette_list[loading=lazy][src=?]", palette_path
  end

  test "visitors have no quick search" do
    get root_path

    assert_select "dialog.sg-palette", 0
  end

  test "the list offers pages and the buyer's own projects, nobody else's" do
    mine = create_project(user: @buyer, title: "Harbour warehouse")
    create_project(user: create_user(name: "Someone Else"), title: "Secret annex")
    sign_in_as @buyer

    get palette_path

    assert_response :success
    assert_select "turbo-frame#palette_list a[href=?]", new_project_path
    assert_select "turbo-frame#palette_list a[href=?]", suppliers_path
    assert_select "turbo-frame#palette_list a[href=?]", project_path(mine), text: /Harbour warehouse/
    assert_select "turbo-frame#palette_list a", text: /Secret annex/, count: 0
    assert_select "turbo-frame#palette_list a[href=?]", approvals_path, 0
  end

  test "an approver gets the approvals page and the projects sent to them, not 'new project'" do
    project = create_ready_project(user: @buyer)
    project.submit_for_approval!(approver: @approver)
    sign_in_as @approver

    get palette_path

    assert_select "turbo-frame#palette_list a[href=?]", approvals_path
    assert_select "turbo-frame#palette_list a[href=?]", project_path(project)
    assert_select "turbo-frame#palette_list a[href=?]", new_project_path, 0
  end

  test "titles are escaped and each row carries its lowercase search text" do
    create_project(user: @buyer, title: "<img src=x> Dock")
    sign_in_as @buyer

    get palette_path

    assert_select "turbo-frame#palette_list img", 0
    assert_select "turbo-frame#palette_list a[data-search*='dock']"
  end

  test "the list needs a signed-in user" do
    get palette_path

    assert_redirected_to new_user_session_path
  end

  test "the list is translated" do
    sign_in_as @buyer

    get locale_path("fr")
    get palette_path
    assert_select "turbo-frame#palette_list h3", text: "Aller à"

    get locale_path("ja")
    get palette_path
    assert_select "turbo-frame#palette_list h3", text: "移動"
  end
end
