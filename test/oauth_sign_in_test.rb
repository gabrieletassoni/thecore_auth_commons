# frozen_string_literal: true

require 'test_helper'
require_relative 'support/oauth_callback'

# Seam "OAuth sign-in": the callback (AUTH-062..071), reached through the Dummy app's
# test_oauth/google route with request.env['omniauth.auth'] set as OmniAuth would.
class OauthSignInTest < ActionDispatch::IntegrationTest
  include OauthCallback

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

  test 'AUTH-064 a new user of an allowed domain is created without admin nor role and signed in' do
    with_allowed_domains('company.com') { callback(' New@Company.com ') }

    assert_redirected_to '/'
    assert_equal 'Successfully authenticated from Google account.', flash[:notice]
    user = User.find_by!(email: 'new@company.com')
    assert_equal ['google', false, []], [user.auth_source, user.admin, user.roles.to_a]
  end

  test 'AUTH-065 an existing user keeps password, admin flag and auth source, only the names change' do
    admin = User.create!(email: 'boss@company.com', password: PASSWORD, password_confirmation: PASSWORD, admin: true)

    callback('Boss@Company.com', name: 'Big', surname: 'Boss')

    assert_redirected_to '/'
    admin.reload
    assert_equal ['Big', 'Boss', true, 'local'], [admin.name, admin.surname, admin.admin, admin.auth_source]
    assert admin.valid_password?(PASSWORD)
  end

  test 'AUTH-066 name and surname come from given_name, first_name or name and family_name, last_name or surname' do
    user = User.create!(email: 'anna@company.com', password: PASSWORD, password_confirmation: PASSWORD)
    [[{ given_name: 'G', first_name: 'F', name: 'N', family_name: 'FA', last_name: 'L', surname: 'S' }, %w[G FA]],
     [{ first_name: 'F', name: 'N', last_name: 'L', surname: 'S' }, %w[F L]],
     [{ name: 'N', surname: 'S' }, %w[N S]]].each do |info, expected|
      get '/test_oauth/google', env: { 'omniauth.auth' => OmniAuth::AuthHash.new(
        provider: 'google_oauth2', uid: 'uid-anna', info: info.merge(email: user.email)
      ) }
      assert_equal expected, user.reload.values_at(:name, :surname)
      delete '/users/sign_out'
    end
  end

  test 'AUTH-068 a locked user is refused with the wrong-password words' do
    User.create!(email: 'anna@company.com', password: PASSWORD, password_confirmation: PASSWORD, locked: true)

    callback('anna@company.com')

    assert_redirected_to new_user_session_path
    assert_equal 'Invalid credentials or password.', flash[:alert]
  end
end
