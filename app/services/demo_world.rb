# The demo set: 48 made-up suppliers in four regions of the world (db/demo/world_suppliers.yml), to try Sagasu with
# suppliers abroad before the real lists are imported. Every one is marked `demo`, which screens show as a "Demo"
# badge, and the whole set goes away with `remove!`. Nothing here ever touches a real supplier.
class DemoWorld
  FILE = Rails.root.join("db/demo/world_suppliers.yml")

  Result = Struct.new(:created, :existing, :removed, :kept, keyword_init: true)

  class << self
    def entries
      YAML.load_file(FILE).map(&:symbolize_keys)
    end

    # Adds the suppliers that are not there yet (by name), so running it twice changes nothing
    def load!
      result = Result.new(created: 0, existing: 0)
      entries.each do |entry|
        if Supplier.exists?(name: entry[:name])
          result.existing += 1
        else
          build(entry).save!
          result.created += 1
        end
      end
      result
    end

    # Removes the demo suppliers nobody works with. One that is on a project's bidder list is kept (and counted):
    # a project is never changed behind the buyer's back.
    def remove!
      result = Result.new(removed: 0, kept: 0)
      Supplier.demo.find_each do |supplier|
        supplier.destroy ? result.removed += 1 : result.kept += 1
      end
      result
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
  end
end
