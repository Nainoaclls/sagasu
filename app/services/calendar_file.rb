# The dates of one approval as a calendar file (.ics) for Outlook, Google Agenda or Apple Calendar: the day a
# decision is wanted (the buyer and the approvers) and the day the suppliers are asked to answer (the buyer).
# All-day events with a reminder the day before. Plain text, no AI; written by hand (RFC 5545: escaped text,
# lines folded at 75 bytes, CRLF line ends).
class CalendarFile
  Event = Struct.new(:uid, :date, :summary, :description, keyword_init: true)

  def initialize(approval, user:, link:, locale: I18n.locale)
    @approval = approval
    @user = user
    @link = link
    @locale = locale
  end

  def events
    @events ||= I18n.with_locale(@locale) { [decision_event, answer_event].compact }
  end

  def filename
    "sagasu-dates-#{@approval.id}.ics"
  end

  def render
    lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Sagasu//Procurement//EN", "CALSCALE:GREGORIAN",
             "METHOD:PUBLISH"]
    events.each { |event| lines.concat(vevent(event)) }
    lines << "END:VCALENDAR"
    "#{lines.flat_map { |line| fold(line) }.join("\r\n")}\r\n"
  end

  private

  # The decision, while it is awaited
  def decision_event
    return unless @approval.pending? && @approval.decision_due_on

    Event.new(uid: "approval-#{@approval.id}-decision@sagasu", date: @approval.decision_due_on,
              summary: t("decision", project: @approval.project.title), description: t("decision_text"))
  end

  # The date suppliers are asked to answer by: the buyer's business
  def answer_event
    return unless @approval.rfq_due_on && @approval.project.user_id == @user.id

    Event.new(uid: "approval-#{@approval.id}-answers@sagasu", date: @approval.rfq_due_on,
              summary: t("answers", project: @approval.project.title), description: t("answers_text"))
  end

  def vevent(event)
    ["BEGIN:VEVENT", "UID:#{event.uid}", "DTSTAMP:#{Time.current.utc.strftime('%Y%m%dT%H%M%SZ')}",
     "DTSTART;VALUE=DATE:#{event.date.strftime('%Y%m%d')}", "DTEND;VALUE=DATE:#{(event.date + 1).strftime('%Y%m%d')}",
     "SUMMARY:#{escape(event.summary)}", "DESCRIPTION:#{escape("#{event.description}\n#{@link}")}",
     "URL:#{@link}", "TRANSP:TRANSPARENT",
     "BEGIN:VALARM", "ACTION:DISPLAY", "DESCRIPTION:#{escape(event.summary)}", "TRIGGER:-P1D", "END:VALARM",
     "END:VEVENT"]
  end

  def escape(text)
    text.to_s.gsub("\\", "\\\\\\\\").gsub(";", "\\;").gsub(",", "\\,").gsub(/\r?\n/, "\\n")
  end

  # A line is at most 75 bytes: the rest goes on the next line, after a space (never inside a character)
  def fold(line)
    return [line] if line.bytesize <= 75

    parts = []
    current = +""
    line.each_char do |char|
      limit = parts.empty? ? 75 : 74
      if current.bytesize + char.bytesize > limit
        parts << current
        current = +""
      end
      current << char
    end
    parts << current
    parts.each_with_index.map { |part, index| index.zero? ? part : " #{part}" }
  end

  def t(key, **)
    I18n.t("calendar.event.#{key}", **)
  end
end
