module RfqTrackingHelper
  # Badge tone + icon per reply state (RfqTracking); the label comes from the locales at render time
  STATE_BADGES = {
    replied: [:success, "fa-reply"],
    late: [:danger, "fa-clock"],
    waiting: [:warning, "fa-hourglass-half"],
    declined: [:neutral, "fa-ban"],
    not_sent: [:outline, "fa-paper-plane"]
  }.freeze
end
