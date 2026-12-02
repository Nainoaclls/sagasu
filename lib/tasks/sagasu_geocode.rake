namespace :sagasu do
  desc "Place on the map every supplier that has an address but no position yet (in the background, one a second)."
  task geocode_suppliers: :environment do
    ids = Supplier.where(latitude: nil).pluck(:id)
    GeocodeSuppliersJob.perform_later(ids) if ids.any?
    puts "#{ids.size} supplier(s) without a position: the lookup runs in the background."
  end
end
