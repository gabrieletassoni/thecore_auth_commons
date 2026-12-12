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

  test 'AUTH-071 without OAUTH_ALLOWED_DOMAINS nobody is created, existing users sign in' do
    with_allowed_domains(nil) do
      callback('stranger@gmail.com')
      assert_redirected_to new_user_session_path
      assert_not User.exists?(email: 'stranger@gmail.com')

      User.create!(email: 'known@gmail.com', password: PASSWORD, password_confirmation: PASSWORD)
      callback('Known@Gmail.com')
      assert_redirected_to '/'
    end
  end

  test 'AUTH-071 OAUTH_ALLOWED_DOMAINS lets those domains create a user, in any letter case' do
    with_allowed_domains(' Company.com , partner.it') do
      callback('new@company.COM')
      assert_redirected_to '/'
      assert User.exists?(email: 'new@company.com')

      callback('stranger@gmail.com')
      assert_redirected_to new_user_session_path
      assert_not User.exists?(email: 'stranger@gmail.com')
    end
  end

  test 'AUTH-070 the first sign-in links the provider id to the user found by email' do
    user = User.create!(email: 'anna@company.com', password: PASSWORD, password_confirmation: PASSWORD)

    callback('anna@company.com', uid: 'g-1')

    assert_redirected_to '/'
    assert_equal %w[google g-1], user.reload.values_at(:oauth_provider, :oauth_uid)
  end

  test 'AUTH-070 once linked, the provider id finds the user, whatever email the provider sends' do
    user = User.create!(email: 'anna@company.com', password: PASSWORD, password_confirmation: PASSWORD)
    callback('anna@company.com', uid: 'g-1')
    delete '/users/sign_out'

    callback('anna.renamed@company.com', uid: 'g-1')

    assert_redirected_to '/'
    assert_equal 'anna@company.com', user.reload.email
    assert_not User.exists?(email: 'anna.renamed@company.com')
  end

  test 'AUTH-070 another provider id with a linked email is refused' do
    User.create!(email: 'anna@company.com', password: PASSWORD, password_confirmation: PASSWORD)
    callback('anna@company.com', uid: 'g-1')
    delete '/users/sign_out'

    callback('anna@company.com', uid: 'g-2')

    assert_redirected_to new_user_session_path
    assert_equal "Your Google account can't sign in here.", flash[:alert]
  end

  test 'AUTH-070 a user created by OAuth is linked at once' do
    with_allowed_domains('company.com') { callback('new@company.com', uid: 'g-9') }

    assert_equal %w[google g-9], User.find_by(email: 'new@company.com').values_at(:oauth_provider, :oauth_uid)
  end

  private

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
