require "test_helper"

# Signed in, the bar keeps navigation, the bell and one account menu; language and theme moved into that menu.
class NavbarTest < ActionDispatch::IntegrationTest
  test "the account menu holds the language links and the theme switch" do
    sign_in_as create_user(name: "Aiko Buyer")

    get projects_path

    assert_select ".sg-nav .dropdown-menu a[href=?]", locale_path("fr")
    assert_select ".sg-nav .dropdown-menu a[href=?]", locale_path("ja")
    assert_select ".sg-nav .dropdown-menu a[href=?][aria-current=true]", locale_path("en")
    assert_select ".sg-nav .dropdown-menu button[data-controller=theme] [data-theme-target=label]", text: "Switch to dark mode"
  end

  test "the bar itself no longer carries the language and theme buttons" do
    sign_in_as create_user(name: "Aiko Buyer")

    get projects_path

    assert_select ".sg-nav button[data-controller=theme]", 1 # only the one inside the account menu
    assert_select ".sg-nav .dropdown-menu button[data-controller=theme]", 1
    assert_select ".sg-nav button[aria-label=Language]", 0
    assert_select ".sg-nav .btn[aria-label*='Account menu']", 1
  end

  test "visitors keep the language and theme buttons in the bar" do
    get root_path

    assert_select ".sg-nav button[aria-label=Language]", 1
    assert_select ".sg-nav button[data-controller=theme][aria-label='Switch to dark mode']", 1
  end

  test "the menu is translated" do
    sign_in_as create_user(name: "Aiko Buyer")

    get locale_path("fr")
    get projects_path
    assert_select ".sg-nav .dropdown-menu .dropdown-header", text: /Langue/
    assert_select ".sg-nav .dropdown-menu a[aria-current=true]", text: /Français/
  end
end
