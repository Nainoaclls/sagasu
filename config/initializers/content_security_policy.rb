# Content security policy: what the browser may load on a Sagasu page.
#
# The page loads Mapbox GL from the jsdelivr CDN (importmap pin), Mapbox tiles and events, the Noto Sans font from
# Google Fonts, and runs Mapbox's worker from a blob:. Scripts are allowed only from this site, the CDN and
# inline scripts that carry the request's nonce (the layout's two small scripts, the importmap).
# Inline style attributes are used here and there (progress bars), hence 'unsafe-inline' for styles: the nonce
# is only on script-src, because a nonce in style-src would switch 'unsafe-inline' off.
#
# Enforced in production; report-only elsewhere (the browser console lists what would be blocked) unless
# SAGASU_CSP=enforce. SAGASU_CSP=report turns the production policy into report-only if a page breaks.
Rails.application.configure do
  enforce = if Rails.env.production?
              ENV["SAGASU_CSP"] != "report"
            else
              ENV["SAGASU_CSP"] == "enforce"
            end

  config.content_security_policy do |policy|
    policy.default_src :self
    policy.base_uri    :self
    policy.form_action :self
    policy.frame_ancestors :none
    policy.object_src  :none
    policy.script_src  :self, "https://cdn.jsdelivr.net"
    policy.style_src   :self, :unsafe_inline, "https://fonts.googleapis.com", "https://cdn.jsdelivr.net"
    policy.font_src    :self, :data, "https://fonts.gstatic.com", "https://cdn.jsdelivr.net"
    policy.img_src     :self, :data, :blob, :https
    policy.connect_src :self, "https://api.mapbox.com", "https://events.mapbox.com", "https://*.tiles.mapbox.com",
                       *(Rails.env.development? ? ["ws://localhost:*", "ws://127.0.0.1:*"] : [])
    policy.worker_src  :self, :blob
    policy.child_src   :self, :blob
  end

  # A new nonce for every response (the session id would be the same for the whole session)
  config.content_security_policy_nonce_generator = ->(_request) { SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]

  config.content_security_policy_report_only = !enforce
end
