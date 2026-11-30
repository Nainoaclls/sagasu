# Sagasu answers a question asked with @sagasu in a project conversation (see Ai::ProjectAssistant).
class ProjectBotJob < ApplicationJob
  include AiJobBroadcasts

  queue_as :default
  discard_on ActiveJob::DeserializationError

  # locale: the language of the screen the question was asked from (the fallback summary follows it)
  def perform(ai_run, message, locale = I18n.default_locale.to_s)
    I18n.with_locale(locale) { Ai::ProjectAssistant.new(message: message, run: ai_run).call }
  rescue StandardError => e
    # Never leave the question unanswered: say it failed, and keep the run's trace
    Rails.logger.error("[ProjectBotJob] #{e.class}: #{e.message}")
    fail_run(ai_run, e)
    ai_run.project.project_messages.create!(bot: true, ai_run: ai_run, body: I18n.t("bot.failed", locale: locale))
  end
end
