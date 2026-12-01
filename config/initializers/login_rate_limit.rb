# Slow down password guessing and sign-up spam: a few attempts a minute per address, then "too many requests".
# Devise's controllers are not ours, so the limit is declared here (Rails 8 rate limiting, kept in the cache store).
Rails.application.config.to_prepare do
  limited = lambda do
    redirect_back_or_to root_path, alert: I18n.t("flashes.application.too_many_attempts"), status: :see_other
  end

  Devise::SessionsController.rate_limit to: 10, within: 3.minutes, only: :create, with: limited,
                                        name: "sign-in"
  Devise::RegistrationsController.rate_limit to: 10, within: 1.hour, only: :create, with: limited,
                                             name: "sign-up"
end
