# Import suppliers from a CSV (Excel): upload, a preview line by line (new, duplicate, problems with the reasons),
# then a confirmation that creates only the new ones. The preview carries what to create in a signed,
# 30-minute token tied to the buyer: nothing is stored in between, and nothing can be added to it.
class SupplierImportsController < ApplicationController
  TOKEN_PURPOSE = :supplier_import

  def new
    authorize Supplier, :create?
  end

  def template
    authorize Supplier, :create?
    send_data SupplierCsvImport.template, filename: "sagasu-suppliers-template.csv", type: "text/csv; charset=utf-8",
                                          disposition: "attachment"
  end

  def create
    authorize Supplier, :create?
    file = params[:csv]
    return back_to_form(:no_file) unless file.respond_to?(:read)

    @import = SupplierCsvImport.new(file.read(SupplierCsvImport::MAX_BYTES + 1))
    @token = verifier.generate({ "user" => current_user.id, "rows" => @import.new_rows.map(&:prepared) },
                               expires_in: 30.minutes, purpose: TOKEN_PURPOSE)
    render :preview
  rescue SupplierCsvImport::Unreadable => e
    back_to_form(e.message)
  end

  def confirm
    authorize Supplier, :create?
    payload = verifier.verified(params[:token].to_s, purpose: TOKEN_PURPOSE)
    return back_to_form(:expired) unless payload && payload["user"] == current_user.id

    rows = Array(payload["rows"])
    created = Supplier.transaction { rows.filter_map { |prepared| SupplierCsvImport.create_from(prepared) } }
    # Their place on the map is looked up in the background, one address a second
    GeocodeSuppliersJob.perform_later(created.map(&:id)) if created.any?
    redirect_to suppliers_path, status: :see_other,
                                notice: t("supplier_import.flash.done", created: created.size,
                                                                        skipped: rows.size - created.size)
  end

  private

  def verifier
    Rails.application.message_verifier(TOKEN_PURPOSE)
  end

  def back_to_form(reason)
    redirect_to new_supplier_import_path, alert: t("supplier_import.flash.#{reason}"), status: :see_other
  end
end
