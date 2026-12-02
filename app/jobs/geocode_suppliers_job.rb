# Places suppliers on the map from their address, after an import (which creates them without a lookup, see
# Supplier#skip_geocode) or for every supplier still without a position (bin/rails sagasu:geocode_suppliers).
# One address at a time with a pause in between: the public Nominatim service allows one request a second.
# An address that is not found leaves the supplier off the map, nothing else changes.
class GeocodeSuppliersJob < ApplicationJob
  PAUSE = 1.1 # seconds between two lookups

  def perform(ids)
    Supplier.where(id: ids).where(latitude: nil).order(:id).each_with_index do |supplier, index|
      next if supplier.geocoding_address.blank?

      pause if index.positive?
      place(supplier)
    end
  end

  private

  def place(supplier)
    latitude, longitude = Geocoder.coordinates(supplier.geocoding_address)
    return unless latitude && longitude

    # Only the position: no validation or callback runs again on data that was already accepted
    supplier.update_columns(latitude: latitude, longitude: longitude, updated_at: Time.current)
  end

  def pause
    sleep(PAUSE) unless Rails.env.test?
  end
end
