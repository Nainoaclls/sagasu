# E-mail copy of a notification, sent only when SAGASU_MAIL_NOTIFICATIONS=1 (see Notification) and when the
# person has not turned it off on their account. It is written in the language they chose there (the default
# language when they chose none).
class NotificationMailer < ApplicationMailer
  def notification
    @notification = params[:notification]
    I18n.with_locale(@notification.user.mail_locale) do
      @message = I18n.t("notifications.messages.#{@notification.message_key}",
                        actor: @notification.actor&.name || I18n.t("notifications.someone"),
                        project: @notification.project.title)
      mail to: @notification.user.email, subject: @message
    end
  end
end
