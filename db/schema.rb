# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_03_110000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ai_runs", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "user_id", null: false
    t.string "kind", null: false
    t.string "model"
    t.text "prompt"
    t.text "output"
    t.string "status", default: "succeeded", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "item_group_id"
    t.string "proposal_state"
    t.index ["item_group_id"], name: "index_ai_runs_on_item_group_id"
    t.index ["kind"], name: "index_ai_runs_on_kind"
    t.index ["project_id", "proposal_state"], name: "index_ai_runs_on_project_and_proposal_state", where: "(proposal_state IS NOT NULL)"
    t.index ["project_id"], name: "index_ai_runs_on_project_id"
    t.index ["user_id"], name: "index_ai_runs_on_user_id"
  end

  create_table "approval_circuits", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "name", null: false
    t.string "circuit", default: "parallel", null: false
    t.bigint "approver_ids", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "user_id, lower((name)::text)", name: "index_approval_circuits_on_user_and_lower_name", unique: true
    t.index ["user_id"], name: "index_approval_circuits_on_user_id"
  end

  create_table "approval_steps", force: :cascade do |t|
    t.bigint "approval_id", null: false
    t.bigint "approver_id", null: false
    t.integer "position", default: 0, null: false
    t.string "status", default: "pending", null: false
    t.text "comment"
    t.datetime "decided_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "delegated_from_id"
    t.datetime "delegated_at"
    t.index ["approval_id", "approver_id"], name: "index_approval_steps_on_approval_id_and_approver_id", unique: true
    t.index ["approval_id", "position"], name: "index_approval_steps_on_approval_id_and_position"
    t.index ["approval_id"], name: "index_approval_steps_on_approval_id"
    t.index ["approver_id"], name: "index_approval_steps_on_approver_id"
    t.index ["delegated_from_id"], name: "index_approval_steps_on_delegated_from_id"
  end

  create_table "approvals", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "approver_id", null: false
    t.string "status", default: "pending", null: false
    t.text "comment"
    t.datetime "decided_at"
    t.jsonb "snapshot", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "circuit", default: "parallel", null: false
    t.date "rfq_due_on"
    t.date "decision_due_on"
    t.datetime "reminded_at"
    t.index ["approver_id", "status"], name: "index_approvals_on_approver_id_and_status"
    t.index ["approver_id"], name: "index_approvals_on_approver_id"
    t.index ["project_id"], name: "index_approvals_on_project_id"
    t.index ["project_id"], name: "index_approvals_one_pending_per_project", unique: true, where: "((status)::text = 'pending'::text)"
  end

  create_table "group_suppliers", force: :cascade do |t|
    t.bigint "item_group_id", null: false
    t.bigint "supplier_id", null: false
    t.bigint "ai_run_id"
    t.boolean "ai_suggested", default: false, null: false
    t.text "ai_reason"
    t.boolean "selected", default: false, null: false
    t.text "feedback_reason"
    t.string "source", default: "search", null: false
    t.string "evidence", default: [], null: false, array: true
    t.string "missing_info", default: [], null: false, array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ai_run_id"], name: "index_group_suppliers_on_ai_run_id"
    t.index ["item_group_id", "supplier_id"], name: "index_group_suppliers_on_item_group_id_and_supplier_id", unique: true
    t.index ["item_group_id"], name: "index_group_suppliers_on_item_group_id"
    t.index ["supplier_id"], name: "index_group_suppliers_on_supplier_id"
  end

  create_table "homologations", force: :cascade do |t|
    t.bigint "supplier_id", null: false
    t.bigint "user_id"
    t.string "certificate", null: false
    t.string "issuer"
    t.string "number"
    t.text "scope"
    t.date "issued_on"
    t.date "expires_on"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_on"], name: "index_homologations_on_expires_on"
    t.index ["supplier_id"], name: "index_homologations_on_supplier_id"
    t.index ["user_id"], name: "index_homologations_on_user_id"
    t.check_constraint "expires_on IS NULL OR issued_on IS NULL OR expires_on >= issued_on", name: "homologations_dates_in_order"
  end

  create_table "item_groups", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.string "title", null: false
    t.text "description"
    t.text "ai_reason"
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "position"], name: "index_item_groups_on_project_id_and_position"
    t.index ["project_id"], name: "index_item_groups_on_project_id"
  end

  create_table "items", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "item_group_id"
    t.string "erp_material"
    t.string "description", null: false
    t.decimal "quantity", precision: 14, scale: 3
    t.string "unit_of_measure"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["item_group_id"], name: "index_items_on_item_group_id"
    t.index ["project_id"], name: "index_items_on_project_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "project_id", null: false
    t.bigint "actor_id"
    t.string "kind", null: false
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["actor_id"], name: "index_notifications_on_actor_id"
    t.index ["project_id"], name: "index_notifications_on_project_id"
    t.index ["user_id", "read_at"], name: "index_notifications_on_user_id_and_read_at"
    t.index ["user_id"], name: "index_notifications_on_user_id"
  end

  create_table "offers", force: :cascade do |t|
    t.bigint "approval_id", null: false
    t.bigint "supplier_id", null: false
    t.decimal "price", precision: 14, scale: 2
    t.string "currency"
    t.integer "lead_time_days"
    t.text "comment"
    t.boolean "awarded", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "awarded_at"
    t.string "source", default: "buyer", null: false
    t.datetime "submitted_at"
    t.jsonb "group_prices", default: {}, null: false
    t.integer "awarded_indexes", default: [], null: false, array: true
    t.datetime "award_notified_at"
    t.datetime "regret_notified_at"
    t.date "delivered_on"
    t.index ["approval_id", "supplier_id"], name: "index_offers_on_approval_id_and_supplier_id", unique: true
    t.index ["approval_id"], name: "index_offers_on_approval_id"
    t.index ["supplier_id"], name: "index_offers_on_supplier_id"
  end

  create_table "project_messages", force: :cascade do |t|
    t.bigint "project_id", null: false
    t.bigint "user_id"
    t.text "body", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "bot", default: false, null: false
    t.bigint "ai_run_id"
    t.index ["ai_run_id"], name: "index_project_messages_on_ai_run_id"
    t.index ["project_id"], name: "index_project_messages_on_project_id"
    t.index ["user_id"], name: "index_project_messages_on_user_id"
  end

  create_table "projects", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "title", null: false
    t.string "erp_rfq"
    t.text "scope"
    t.string "client_name"
    t.string "client_area"
    t.decimal "budget_amount", precision: 14, scale: 2
    t.string "budget_currency", default: "JPY", null: false
    t.string "status", default: "draft", null: false
    t.text "buyer_comment"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "closed_at"
    t.datetime "archived_at"
    t.jsonb "exchange_rates", default: {}, null: false
    t.index ["archived_at"], name: "index_projects_on_archived_at"
    t.index ["status"], name: "index_projects_on_status"
    t.index ["user_id"], name: "index_projects_on_user_id"
  end

  create_table "reviews", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "supplier_id", null: false
    t.bigint "project_id"
    t.integer "rating", null: false
    t.text "comment", null: false
    t.string "visibility", default: "organization", null: false
    t.boolean "ai_usable", default: true, null: false
    t.string "status", default: "unverified", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "criteria", default: {}, null: false
    t.boolean "demo", default: false, null: false
    t.index ["project_id"], name: "index_reviews_on_project_id"
    t.index ["supplier_id"], name: "index_reviews_on_supplier_id"
    t.index ["user_id"], name: "index_reviews_on_user_id"
    t.check_constraint "rating >= 1 AND rating <= 5", name: "reviews_rating_range"
  end

  create_table "rfq_invitations", force: :cascade do |t|
    t.bigint "approval_id", null: false
    t.bigint "supplier_id", null: false
    t.bigint "user_id"
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "declined_at"
    t.datetime "reminded_at"
    t.string "reply_token"
    t.datetime "opened_at"
    t.index ["approval_id", "supplier_id"], name: "index_rfq_invitations_on_approval_id_and_supplier_id", unique: true
    t.index ["approval_id"], name: "index_rfq_invitations_on_approval_id"
    t.index ["reply_token"], name: "index_rfq_invitations_on_reply_token", unique: true
    t.index ["supplier_id"], name: "index_rfq_invitations_on_supplier_id"
    t.index ["user_id"], name: "index_rfq_invitations_on_user_id"
  end

  create_table "supplier_questions", force: :cascade do |t|
    t.bigint "approval_id", null: false
    t.bigint "supplier_id", null: false
    t.text "body", null: false
    t.text "answer"
    t.boolean "shared", default: true, null: false
    t.datetime "answered_at"
    t.bigint "answered_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["answered_by_id"], name: "index_supplier_questions_on_answered_by_id"
    t.index ["approval_id", "supplier_id"], name: "index_supplier_questions_on_approval_id_and_supplier_id"
    t.index ["approval_id"], name: "index_supplier_questions_on_approval_id"
    t.index ["supplier_id"], name: "index_supplier_questions_on_supplier_id"
  end

  create_table "suppliers", force: :cascade do |t|
    t.string "name", null: false
    t.string "country", default: "Japan", null: false
    t.string "category", null: false
    t.string "tax_id"
    t.string "erp_vendor_code"
    t.string "website"
    t.text "description"
    t.string "city"
    t.string "prefecture"
    t.string "delivery_areas", default: [], null: false, array: true
    t.integer "monthly_capacity"
    t.string "capacity_unit"
    t.integer "lead_time_days"
    t.string "certifications", default: [], null: false, array: true
    t.string "source_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.float "latitude"
    t.float "longitude"
    t.string "contact_name"
    t.string "email"
    t.string "phone"
    t.boolean "active", default: true, null: false
    t.boolean "demo", default: false, null: false
    t.index ["category"], name: "index_suppliers_on_category"
    t.index ["erp_vendor_code"], name: "index_suppliers_on_erp_vendor_code", unique: true, where: "(erp_vendor_code IS NOT NULL)"
    t.index ["latitude", "longitude"], name: "index_suppliers_on_latitude_and_longitude"
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name", default: "", null: false
    t.string "role", default: "buyer", null: false
    t.string "locale"
    t.boolean "email_notifications", default: true, null: false
    t.date "away_until"
    t.bigint "stand_in_id"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["role"], name: "index_users_on_role"
    t.index ["stand_in_id"], name: "index_users_on_stand_in_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ai_runs", "item_groups", on_delete: :nullify
  add_foreign_key "ai_runs", "projects"
  add_foreign_key "ai_runs", "users"
  add_foreign_key "approval_circuits", "users"
  add_foreign_key "approval_steps", "approvals"
  add_foreign_key "approval_steps", "users", column: "approver_id"
  add_foreign_key "approval_steps", "users", column: "delegated_from_id"
  add_foreign_key "approvals", "projects"
  add_foreign_key "approvals", "users", column: "approver_id"
  add_foreign_key "group_suppliers", "ai_runs", on_delete: :nullify
  add_foreign_key "group_suppliers", "item_groups"
  add_foreign_key "group_suppliers", "suppliers"
  add_foreign_key "homologations", "suppliers"
  add_foreign_key "homologations", "users"
  add_foreign_key "item_groups", "projects"
  add_foreign_key "items", "item_groups", on_delete: :nullify
  add_foreign_key "items", "projects"
  add_foreign_key "notifications", "projects", on_delete: :cascade
  add_foreign_key "notifications", "users"
  add_foreign_key "notifications", "users", column: "actor_id", on_delete: :nullify
  add_foreign_key "offers", "approvals"
  add_foreign_key "offers", "suppliers"
  add_foreign_key "project_messages", "ai_runs", on_delete: :nullify
  add_foreign_key "project_messages", "projects"
  add_foreign_key "project_messages", "users"
  add_foreign_key "projects", "users"
  add_foreign_key "reviews", "projects"
  add_foreign_key "reviews", "suppliers"
  add_foreign_key "reviews", "users"
  add_foreign_key "rfq_invitations", "approvals"
  add_foreign_key "rfq_invitations", "suppliers"
  add_foreign_key "rfq_invitations", "users"
  add_foreign_key "supplier_questions", "approvals"
  add_foreign_key "supplier_questions", "suppliers"
  add_foreign_key "supplier_questions", "users", column: "answered_by_id"
  add_foreign_key "users", "users", column: "stand_in_id", on_delete: :nullify
end
