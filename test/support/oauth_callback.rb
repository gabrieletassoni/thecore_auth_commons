# frozen_string_literal: true

# The OAuth callback as OmniAuth leaves it, for the OAuth sign-in tests.
module OauthCallback
  def with_allowed_domains(value)
    original = ENV.fetch('OAUTH_ALLOWED_DOMAINS', nil)
    value.nil? ? ENV.delete('OAUTH_ALLOWED_DOMAINS') : ENV['OAUTH_ALLOWED_DOMAINS'] = value
    yield
  ensure
    original.nil? ? ENV.delete('OAUTH_ALLOWED_DOMAINS') : ENV['OAUTH_ALLOWED_DOMAINS'] = original
  end

  # Each account has its own provider id unless the test says otherwise.
  def callback(email, name: 'Work', surname: 'Er', uid: "uid-#{email.to_s.strip.downcase}")
    auth = OmniAuth::AuthHash.new(provider: 'google_oauth2', uid: uid,
                                  info: { email: email, first_name: name, last_name: surname })
    get '/test_oauth/google', env: { 'omniauth.auth' => auth }
  end

  def capture_log
    log = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)
    yield
    log.string
  ensure
    Rails.logger = original
  end
end
