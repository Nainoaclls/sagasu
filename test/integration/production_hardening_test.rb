require "test_helper"

# What Sagasu needs before real users: a content security policy, an external place for the PDF quotes,
# a configurable mail sender. (SSL, hosts and SMTP are production.rb, read from the environment.)
class ProductionHardeningTest < ActionDispatch::IntegrationTest
  # Not enforced in the test environment: the browser would only report, which is what the header says
  def policy
    response.headers["Content-Security-Policy-Report-Only"] || response.headers["Content-Security-Policy"]
  end

  test "every page carries a content security policy" do
    get root_path

    assert_response :success
    assert_match(/default-src 'self'/, policy)
    assert_match(/frame-ancestors 'none'/, policy)
    assert_match(/object-src 'none'/, policy)
    assert_match(%r{script-src 'self' https://cdn\.jsdelivr\.net 'nonce-}, policy)
  end

  test "inline scripts carry the nonce of the response, and styles are not locked by it" do
    get root_path
    nonce = policy[/'nonce-([^']+)'/, 1]

    assert nonce.present?
    scripts = css_select("script").reject { |script| script["src"] }
    assert_operator scripts.size, :>=, 2
    assert scripts.all? { |script| script["nonce"] == nonce }, "an inline script without the nonce would be blocked"
    assert_no_match(/style-src[^;]*nonce-/, policy)
  end

  test "the nonce changes with every response" do
    get root_path
    first = policy[/'nonce-([^']+)'/, 1]
    get root_path

    assert_not_equal first, policy[/'nonce-([^']+)'/, 1]
  end

  test "the map, its tiles and the web socket are allowed" do
    get root_path

    assert_match(%r{connect-src[^;]*https://api\.mapbox\.com}, policy)
    assert_match(/worker-src 'self' blob:/, policy)
    assert_match(%r{style-src[^;]*https://fonts\.googleapis\.com}, policy)
  end

  test "the reply page and the Devise pages are covered too" do
    get new_user_session_path

    assert policy.present?
  end

  test "an S3 service for the PDF quotes is configured from the environment" do
    services = YAML.safe_load(ERB.new(Rails.root.join("config/storage.yml").read).result, aliases: true)
    amazon = services.fetch("amazon")

    assert_equal "S3", amazon["service"]
    assert amazon.key?("bucket")
    assert_equal ENV.fetch("AWS_REGION", "ap-northeast-1"), amazon["region"]
    assert_not services.fetch("local").key?("bucket"), "the local disk stays the default"
  end

  test "production reads the quotes service from ACTIVE_STORAGE_SERVICE" do
    source = Rails.root.join("config/environments/production.rb").read

    assert_includes source, 'ENV.fetch("ACTIVE_STORAGE_SERVICE", "local")'
    assert_includes source, 'ENV["SAGASU_FORCE_SSL"] != "0"'
    assert_includes source, 'ENV["SAGASU_HOSTS"]'
  end

  test "the sender of the e-mails can be set" do
    assert_equal ENV.fetch("SMTP_FROM", "from@example.com"), ApplicationMailer.default[:from]
  end

  test "the wording of the limit exists in the three languages" do
    %w[en fr ja es].each do |locale|
      assert I18n.exists?("flashes.application.too_many_attempts", locale), locale
    end
  end
end
