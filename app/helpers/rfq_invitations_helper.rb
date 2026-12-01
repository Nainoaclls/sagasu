module RfqInvitationsHelper
  # Gmail compose URLs get refused beyond a couple of thousand characters: past that the body is left out
  # (the buyer copies the text with the copy button) rather than sending a truncated message.
  GMAIL_URL_LIMIT = 2_000

  # A link that opens a Gmail draft to the supplier, for buyers who work in a browser mailbox
  # rather than a mail app (the mailto link). Nothing is sent by Sagasu.
  def gmail_compose_url(to:, subject:, body:)
    params = { view: "cm", fs: "1", to: to, su: subject }
    url = "https://mail.google.com/mail/?#{encode_query(params)}"
    full = "#{url}&body=#{ERB::Util.url_encode(body)}"
    full.length <= GMAIL_URL_LIMIT ? full : url
  end

  private

  def encode_query(params)
    params.map { |key, value| "#{key}=#{ERB::Util.url_encode(value.to_s)}" }.join("&")
  end
end
