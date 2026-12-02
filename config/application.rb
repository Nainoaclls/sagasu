require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Sagasu
  class Application < Rails::Application
    config.generators do |generate|
      generate.assets false
      generate.helper false
      generate.test_framework :test_unit, fixture: false
    end
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # Sagasu's first users are buyers in Tokyo
    config.time_zone = "Tokyo"

    # UI in English, French, Japanese and Spanish; English stays the default
    config.i18n.available_locales = %i[en fr ja es]
    config.i18n.default_locale = :en
    # E-mail copies of notifications are off until SMTP is configured and this is switched on
    config.x.mail_notifications = ENV["SAGASU_MAIL_NOTIFICATIONS"] == "1"
    # The buyer can send an RFQ invitation from Sagasu once SMTP is configured (always offered in development
    # and test, where nothing leaves the machine)
    config.x.supplier_mail = ENV["SMTP_ADDRESS"].present? || !Rails.env.production?
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
