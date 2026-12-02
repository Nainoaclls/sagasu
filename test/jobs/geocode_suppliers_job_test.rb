require "test_helper"

# Imported suppliers are placed on the map afterwards, in the background, one address at a time.
class GeocodeSuppliersJobTest < ActiveJob::TestCase
  setup do
    Geocoder::Lookup::Test.add_stub("Valencia, Comunidad Valenciana, Spain", [{ "coordinates" => [39.47, -0.38] }])
  end

  teardown do
    Geocoder::Lookup::Test.delete_stub("Valencia, Comunidad Valenciana, Spain")
  end

  def imported(name, **attributes)
    Supplier.new({ name: name, category: "masonry" }.merge(attributes)).tap do |supplier|
      supplier.skip_geocode = true
      supplier.save!
    end
  end

  test "a supplier whose address is found gets its position, the others stay off the map" do
    found = imported("Iberia Bricks", country: "Spain", city: "Valencia", prefecture: "Comunidad Valenciana")
    unknown = imported("Nowhere Bricks", city: "Atlantis Town")
    blank = imported("No Address", prefecture: nil)

    GeocodeSuppliersJob.perform_now([found.id, unknown.id, blank.id])

    assert_equal [39.47, -0.38], [found.reload.latitude, found.longitude]
    assert_nil unknown.reload.latitude
    assert_includes Supplier.with_coordinates, found
  end

  test "a supplier already placed is not looked up again" do
    placed = imported("Placed Bricks", country: "Spain", city: "Valencia", prefecture: "Comunidad Valenciana",
                                       latitude: 1.0, longitude: 2.0)

    GeocodeSuppliersJob.perform_now([placed.id])

    assert_equal [1.0, 2.0], [placed.reload.latitude, placed.longitude]
  end

  test "the task enqueues every supplier without a position" do
    require "rake"
    imported("Iberia Bricks", country: "Spain", city: "Valencia", prefecture: "Comunidad Valenciana")
    Rails.application.load_tasks unless Rake::Task.task_defined?("sagasu:geocode_suppliers")

    assert_enqueued_jobs 1, only: GeocodeSuppliersJob do
      assert_output(/1 supplier/) { Rake::Task["sagasu:geocode_suppliers"].execute }
    end
  end
end

# The import enqueues the lookup for the suppliers it created, and looks nothing up during the request.
class GeocodeAfterImportTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "confirming an import enqueues the lookup of the new suppliers" do
    sign_in_as create_user
    csv = "name,category,country,state,city\nIberia Bricks,masonry,Spain,Comunidad Valenciana,Valencia\n"
    post supplier_import_path, params: { csv: Rack::Test::UploadedFile.new(StringIO.new(csv), "text/csv",
                                                                           original_filename: "s.csv") }
    token = css_select("form[action='#{confirm_supplier_import_path}'] input[name=token]").first["value"]

    assert_enqueued_jobs 1, only: GeocodeSuppliersJob do
      post confirm_supplier_import_path, params: { token: token }
    end
    assert_nil Supplier.find_by!(name: "Iberia Bricks").latitude
  end
end
