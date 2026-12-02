# The demo set: 120 made-up suppliers in four regions of the world (db/demo/world_suppliers.yml), each with a few
# made-up reviews (db/demo/review_comments.yml), to try Sagasu with suppliers abroad before the real lists are
# imported. Suppliers and reviews are marked `demo`, which screens show as a "Demo" badge; the AI never reads a demo
# review; and the whole set goes away with `remove!`. Nothing here ever touches a real supplier or a real review.
class DemoWorld
  FILE = Rails.root.join("db/demo/world_suppliers.yml")
  COMMENTS_FILE = Rails.root.join("db/demo/review_comments.yml")

  # The made-up people who "wrote" the demo reviews: no one can sign in as them (random password, reserved domain)
  REVIEWER_DOMAIN = "demo.sagasu.invalid".freeze
  REVIEWERS = 6

  # The stars a made-up review of each tone can give
  RATINGS = { "positive" => [5, 5, 4, 4], "mixed" => [3, 3, 4, 2], "negative" => [1, 2, 2] }.freeze

  Result = Struct.new(:created, :existing, :reviews, :removed, :kept, keyword_init: true)

  class << self
    def entries
      YAML.load_file(FILE).map(&:symbolize_keys)
    end

    # Adds the suppliers that are not there yet (by name), and reviews for the demo suppliers that have none, so
    # running it twice changes nothing
    def load!
      result = Result.new(created: 0, existing: 0, reviews: 0)
      entries.each do |entry|
        supplier = Supplier.find_by(name: entry[:name])
        if supplier
          result.existing += 1
        else
          supplier = build(entry)
          supplier.save!
          result.created += 1
        end
        result.reviews += add_reviews(supplier) if supplier.demo? && supplier.reviews.none?
      end
      result
    end

    # Removes the demo suppliers (and their demo reviews) nobody works with. One that is on a project's bidder list,
    # or that someone really reviewed, is kept and counted: neither a project nor a real review is ever lost.
    def remove!
      result = Result.new(removed: 0, kept: 0)
      Supplier.demo.find_each do |supplier|
        if supplier.reviews.where(demo: false).exists? || !supplier.destroy
          result.kept += 1
        else
          result.removed += 1
        end
      end
      reviewers.find_each { |user| user.destroy unless Review.exists?(user_id: user.id) }
      result
    end

    def reviewers
      User.where("email LIKE ?", "%@#{REVIEWER_DOMAIN}")
    end

    private

    def build(entry)
      slug = entry[:name].parameterize
      Supplier.new(
        name: entry[:name], country: entry[:country], city: entry[:city], prefecture: entry[:state],
        category: entry[:category], latitude: entry[:lat], longitude: entry[:lng],
        delivery_areas: entry[:areas], monthly_capacity: entry[:capacity], capacity_unit: entry[:unit],
        lead_time_days: entry[:lead], certifications: entry[:certs], description: entry[:desc],
        website: "https://#{slug}.example", email: "sales@#{slug}.example", demo: true, skip_geocode: true
      )
    end

    # Three to five made-up reviews, the same ones every time for a given supplier (seeded by its name): mostly good,
    # some mixed, a few critical. Spread over the last year and a half, some verified, never read by the AI.
    def add_reviews(supplier)
      random = Random.new(Zlib.crc32(supplier.name))
      count = 3 + random.rand(3)
      people = demo_reviewers
      count.times do |index|
        tone = tone_for(random)
        rating = rating_for(tone, random)
        Review.create!(
          user: people[(index + random.rand(people.size)) % people.size], supplier: supplier, rating: rating,
          comment: comments.fetch(tone).sample(random: random), criteria: criteria_for(rating, random),
          visibility: "organization", status: status_for(tone, index, random), ai_usable: false, demo: true,
          created_at: random.rand(10..540).days.ago
        )
      end
      count
    end

    def tone_for(random)
      roll = random.rand(100)
      if roll < 60 then "positive"
      elsif roll < 88 then "mixed"
      else "negative"
      end
    end

    def rating_for(tone, random)
      RATINGS.fetch(tone).sample(random: random)
    end

    # Most reviews rate the four criteria too, a little above or below the overall stars
    def criteria_for(rating, random)
      return {} if random.rand(100) < 25

      Review::CRITERIA.index_with { (rating + random.rand(-1..1)).clamp(1, 5) }
    end

    # Positive reviews are mostly verified; a critical one is either still an observation or disputed
    def status_for(tone, index, random)
      return (index.even? || random.rand(100) < 40 ? "verified" : "unverified") if tone == "positive"
      return "verified" if tone == "mixed" && random.rand(100) < 50

      tone == "negative" && random.rand(100) < 30 ? "disputed" : "unverified"
    end

    def comments
      @comments ||= YAML.load_file(COMMENTS_FILE)
    end

    def demo_reviewers
      Array.new(REVIEWERS) do |index|
        email = "demo-reviewer-#{index + 1}@#{REVIEWER_DOMAIN}"
        User.find_by(email: email) ||
          User.create!(name: "Demo reviewer #{index + 1}", email: email, role: "buyer",
                       password: SecureRandom.hex(16))
      end
    end
  end
end
