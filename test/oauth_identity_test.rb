# frozen_string_literal: true

require 'test_helper'
require_relative 'support/oauth_callback'

# AUTH-070 (#40): OAuth users are found by the provider's own id, linked at the first sign-in.
class OauthIdentityTest < ActionDispatch::IntegrationTest
  include OauthCallback

  PASSWORD = 'Local-Pass-123!'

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
end
