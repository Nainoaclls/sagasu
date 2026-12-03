module ProjectMessagesHelper
  # The people of a project's conversation, loaded once per page (every message of the feed asks)
  def conversation_people(project)
    (@conversation_people ||= {})[project.id] ||= project.conversation_participants.to_a
  end

  # A message as paragraphs, with the people it names (@first name) in bold. The text is escaped first;
  # simple_format then sanitizes, keeping only the <strong> added here.
  def message_body(message)
    text = ERB::Util.html_escape(message.body).to_str
    names = message.mentioned_users(conversation_people(message.project)).flat_map do |person|
      ProjectMessage.names_of(person).map { |name| ERB::Util.html_escape(name).to_str }
    end
    if names.any?
      pattern = ProjectMessage.mention_pattern(names)
      text = text.gsub(pattern) { |found| %(<strong class="sg-mention">#{found}</strong>) }
    end
    simple_format(text, {}, wrapper_tag: "p")
  end
end
