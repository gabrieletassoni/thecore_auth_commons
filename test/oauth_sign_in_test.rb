# frozen_string_literal: true

require 'test_helper'

# Seam "OAuth sign-in": the callback (AUTH-062..071), reached through the Dummy app's
# test_oauth/google route with request.env['omniauth.auth'] set as OmniAuth would.
class OauthSignInTest < ActionDispatch::IntegrationTest
  PASSWORD = 'Local-Pass-123!'

  teardown { I18n.reload! }

  test 'AUTH-067 a refused callback shows a translated generic message, never the email' do
    callback('not-an-email')

    assert_redirected_to new_user_session_path
    assert_equal "Your Google account can't sign in here.", flash[:alert]

    I18n.with_locale(:it) { callback('') }
    assert_equal 'Il tuo account Google non può accedere qui.', flash[:alert]
  end

  test 'AUTH-069 the callback logs the provider and the outcome, no personal data' do
    log = capture_log { callback('not-an-email', name: 'Secret', surname: 'Person') }

    assert_includes log, 'OAuth Google: refused'
    assert_no_match(/not-an-email|Secret|Person/, log)
  end

  private

  def callback(email, name: 'Work', surname: 'Er', uid: '123')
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
