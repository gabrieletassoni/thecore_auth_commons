# frozen_string_literal: true

require 'test_helper'

# Seam "Local and LDAP sign-in": POST /users/sign_in (AUTH-046..061). LDAP answers come from a
# stubbed Ldap::Authenticator#auth_on_single_server (no LDAP server in CI), except where a real
# unreachable address is the point.
class SignInTest < ActionDispatch::IntegrationTest
  PASSWORD = 'Local-Pass-123!'

  setup do
    @mario = User.create!(email: 'mario@example.com', password: PASSWORD, password_confirmation: PASSWORD)
  end

  test 'AUTH-048 a sign-in form without user fields is refused like a wrong password' do
    [{ foo: 1 }, { user: 'x' }].each do |params|
      post '/users/sign_in', params: params

      assert_response :unauthorized
      assert_equal 'Invalid credentials or password.', flash[:alert]
    end
  end
end
