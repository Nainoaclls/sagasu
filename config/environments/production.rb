require "active_support/core_ext/integer/time"

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Uploaded files (the PDF quotes): the local disk by default, an external service for a real deployment.
  # ACTIVE_STORAGE_SERVICE=amazon (config/storage.yml) keeps them across deploys.
  config.active_storage.service = ENV.fetch("ACTIVE_STORAGE_SERVICE", "local").to_sym

  # Sagasu is served behind an SSL-terminating proxy (Kamal proxy, load balancer): assume HTTPS, redirect HTTP,
  # send Strict-Transport-Security and mark the cookies secure. SAGASU_FORCE_SSL=0 turns this off for a trial on
  # plain HTTP. The health check stays reachable over HTTP.
  if ENV["SAGASU_FORCE_SSL"] != "0"
    config.assume_ssl = true
    config.force_ssl = true
    config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }
  end

  # Log to STDOUT with the current request id as a default log tag.
  config.log_tags = [ :request_id ]
  config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)

  # Change to "debug" to log everything (including potentially personally-identifiable information!).
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/up"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # Replace the default in-process memory cache store with a durable alternative.
  config.cache_store = :solid_cache_store

  # Replace the default in-process and non-durable queuing backend for Active Job.
  config.active_job.queue_adapter = :solid_queue
  config.solid_queue.connects_to = { database: { writing: :queue } }

  # Ignore bad email addresses and do not raise email delivery errors.
  # Set this to true and configure the email server for immediate delivery to raise delivery errors.
  # config.action_mailer.raise_delivery_errors = false

  # Host used by the links in e-mails (SAGASU_HOST, e.g. sagasu.example.com) and the protocol that goes with it.
  config.action_mailer.default_url_options = { host: ENV.fetch("SAGASU_HOST", "example.com"),
                                               protocol: ENV["SAGASU_FORCE_SSL"] == "0" ? "http" : "https" }

  # Outgoing SMTP server, from the environment: SMTP_ADDRESS turns it on (SMTP_PORT; SMTP_USERNAME and
  # SMTP_PASSWORD when the server asks for a login, SMTP_AUTHENTICATION plain / login / cram_md5, plain by
  # default; SMTP_FROM is the sender, see ApplicationMailer). Without SMTP_ADDRESS nothing is sent: no attempt
  # to reach a mail server that is not there. Check it with: bin/rails sagasu:mail_test TO=you@example.com
  if ENV["SMTP_ADDRESS"].present?
    config.action_mailer.delivery_method = :smtp
    config.action_mailer.raise_delivery_errors = true
    smtp = { address: ENV["SMTP_ADDRESS"], port: ENV.fetch("SMTP_PORT", "587").to_i, enable_starttls_auto: true }
    if ENV["SMTP_USERNAME"].present?
      smtp.merge!(user_name: ENV["SMTP_USERNAME"], password: ENV["SMTP_PASSWORD"],
                  authentication: ENV.fetch("SMTP_AUTHENTICATION", "plain").to_sym)
    end
    config.action_mailer.smtp_settings = smtp
  else
    config.action_mailer.perform_deliveries = false
  end

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # DNS rebinding and Host header protection: SAGASU_HOSTS lists the host names the app answers to, separated by
  # commas (sagasu.example.com,www.sagasu.example.com). Unset, any host is accepted: set it before going live.
  # The health check stays reachable whatever the host.
  allowed_hosts = ENV["SAGASU_HOSTS"].to_s.split(",").map(&:strip).compact_blank
  config.hosts = allowed_hosts if allowed_hosts.any?
  config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
end
