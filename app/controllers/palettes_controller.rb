# The list inside the quick-search dialog (Ctrl/⌘ + K): pages, actions and the user's own projects.
# Loaded lazily the first time the dialog opens, so no page pays for it.
class PalettesController < ApplicationController
  LIMIT = 30

  def show
    skip_authorization # nothing to authorize: the list only holds what the user's policies already show
    @projects = policy_scope(Project).unarchived.recent_first.limit(LIMIT)
  end
end
