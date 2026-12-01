class LocalesController < ApplicationController
  skip_before_action :authenticate_user!

  # Language switcher: remember the choice in a cookie, and on the account when signed in (so it follows the
  # person to another device and into their e-mails), then go back where the user was
  def update
    cookies.permanent[:locale] = params[:locale]
    current_user&.update_column(:locale, params[:locale])
    redirect_back_or_to root_path
  end
end
