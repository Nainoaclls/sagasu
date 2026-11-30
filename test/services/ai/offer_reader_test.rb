require "test_helper"

class OfferReaderTest < ActiveSupport::TestCase
  setup do
    @buyer = create_user(name: "Aiko Buyer")
    @project = create_project(user: @buyer, budget_currency: "JPY")
  end

  def read(text)
    Ai::OfferReader.new(project: @project, user: @buyer, text: text).call
  end

  def with_model(answer = nil, error: nil)
    seen = {}
    structured = lambda do |instructions:, payload:, schema:|
      seen.merge!(instructions: instructions, payload: payload, schema: schema)
      raise error if error

      answer
    end
    with_class_methods(Ai::Client, available?: true, structured: structured) { yield }
    seen
  end

  test "without AI the plain reader finds the amount, its currency and the lead time in English" do
    reading = read("Hello, we can offer ¥480,000 in total. Lead time is 10 days. This quote is valid for 30 days.")

    assert_equal 480_000, reading.price
    assert_equal "JPY", reading.currency
    assert_equal 10, reading.lead_time_days, "the 30 days of validity are not the lead time"
    assert reading.found?
    assert_equal :fallback, reading.status
    assert_equal Ai::Client::LOCAL_MODEL, reading.run.model
  end

  test "in Japanese: yen, business days, and the validity left alone" do
    reading = read("お見積金額は1,250,000円です。納期は発注後14営業日、有効期限は30日です。")

    assert_equal [1_250_000, "JPY", 14], [reading.price, reading.currency, reading.lead_time_days]
  end

  test "万円 and weeks" do
    reading = read("総額48万円、納期は3週間です。")

    assert_equal [480_000, 21], [reading.price, reading.lead_time_days]
  end

  test "in French: a space between thousands, euros, weeks" do
    reading = read("Notre prix : 12 500 € HT. Délai de livraison : 2 semaines.")

    assert_equal [12_500, "EUR", 14], [reading.price, reading.currency, reading.lead_time_days]
  end

  test "dollars, and a date is not a number of days" do
    reading = read("Total $12,000. Please answer by 12月25日.")

    assert_equal [12_000, "USD"], [reading.price, reading.currency]
    assert_nil reading.lead_time_days
  end

  test "a reply with nothing to find gives nothing, and says so" do
    reading = read("Thank you for your request, we will get back to you.")

    assert_not reading.found?
    assert_nil reading.price
    assert_nil reading.lead_time_days
  end

  test "every reading is a traced run, kept out of the project timeline" do
    assert_difference -> { @project.ai_runs.offer_reading.count }, 1 do
      read("¥100,000, 5 days")
    end

    run = @project.ai_runs.offer_reading.last
    assert_equal @buyer, run.user
    assert_includes run.prompt, "¥100,000, 5 days"
    assert_empty ProjectTimeline.new(@project).events.select { |event| event.ai_status.present? }
  end

  test "with AI the model's fields are used, cleaned, and it only sees the reply and the default currency" do
    seen = with_model({ "price" => 480_000, "currency" => "JPY", "lead_time_days" => 10,
                        "conditions" => "  Valid 30 days,\n delivery to Tokyo included. " }) do
      @reading = read("Our offer: 480000 yen, 10 days, valid 30 days, delivery to Tokyo included.")
    end

    assert_equal [480_000, "JPY", 10, "Valid 30 days, delivery to Tokyo included."],
                 [@reading.price, @reading.currency, @reading.lead_time_days, @reading.conditions]
    assert_equal :succeeded, @reading.status
    assert_equal Ai::Client::MODEL, @reading.run.model
    assert_equal %i[default_currency reply], seen[:payload].keys.sort
    assert_equal "JPY", seen[:payload][:default_currency]
    assert_equal Ai::Prompts::OFFER_READING, seen[:instructions]
  end

  test "insane values from the model never reach the form" do
    with_model({ "price" => -5, "currency" => "BTC", "lead_time_days" => 99_999, "conditions" => "x" * 900 }) do
      @reading = read("whatever")
    end

    assert_nil @reading.price
    assert_nil @reading.currency
    assert_nil @reading.lead_time_days
    assert_equal 500, @reading.conditions.length
  end

  test "an empty answer, an error or a timeout falls back to the plain reader" do
    with_model({ "price" => nil, "currency" => nil, "lead_time_days" => nil, "conditions" => nil }) do
      assert_equal :fallback, read("¥1,000, 3 days").status
    end
    with_model(error: Faraday::ConnectionFailed.new("offline")) do
      assert_equal 1_000, read("¥1,000, 3 days").price
    end
    with_model(error: Timeout::Error.new) do
      assert_equal 3, read("¥1,000, 3 days").lead_time_days
    end
  end

  test "very long text is cut before it goes anywhere" do
    reading = read("¥1,000 " + ("a" * 20_000))

    assert_operator reading.run.prompt.length, :<=, 20_000
    assert_equal 1_000, reading.price
  end
end
