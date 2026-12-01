# The buyer's purchasing overview: spend against budgets, by supplier and category, and how long each step takes.
class PurchasingController < ApplicationController
  def show
    authorize :purchasing
    @stats = PurchasingStats.new(current_user, period: params[:period])
  end
end
