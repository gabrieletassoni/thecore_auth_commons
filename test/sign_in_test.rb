# frozen_string_literal: true

require 'test_helper'
require_relative 'support/fake_ldap'

# Seam "Local and LDAP sign-in", local half: POST /users/sign_in (AUTH-046..048); the LDAP half is
# ldap_sign_in_test.rb. LDAP answers come from a
# stubbed Ldap::Authenticator#auth_on_single_server (no LDAP server in CI), except where a real
# unreachable address is the point.
class SignInTest < ActionDispatch::IntegrationTest
  include FakeLdap

  PASSWORD = 'Local-Pass-123!'

  setup do
    FakeNetLdap.entries = []
    FakeNetLdap.filters = []
    @mario = User.create!(email: 'mario@example.com', password: PASSWORD, password_confirmation: PASSWORD)
    FakeDirectory.entries = {}
  end

  teardown { FakeDirectory.entries = {} }

  test 'AUTH-048 a sign-in form without user fields is refused like a wrong password' do
    [{ foo: 1 }, { user: 'x' }].each do |params|
      post '/users/sign_in', params: params

      assert_response :unauthorized
      assert_equal 'Invalid credentials or password.', flash[:alert]
    end
  end

  test 'AUTH-046 the right local password signs in, email in any case and with spaces' do
    post '/users/sign_in', params: { user: { email: ' MARIO@Example.com ', password: PASSWORD, remember_me: '1' } }

    assert_redirected_to '/'
    assert_equal 'Signed in successfully.', flash[:notice]
    assert_equal 1, @mario.reload.sign_in_count
    assert cookies['remember_user_token'].present?
  end

  test 'AUTH-047 wrong, blank, unknown or locked: 401 and the same words' do
    locked = User.create!(email: 'locked@example.com', password: PASSWORD, password_confirmation: PASSWORD,
                          locked: true)
    [['mario@example.com', 'Wrong-Pass-1!'], ['mario@example.com', ''], ['nobody@example.com', PASSWORD],
     [locked.email, PASSWORD]].each do |email, password|
      sign_in(email, password)

      assert_response :unauthorized
      assert_equal 'Invalid credentials or password.', flash[:alert]
    end
  end

  private

  def sign_in(email, password)
    post '/users/sign_in', params: { user: { email: email, password: password } }
  end

  def capture_log(level = :info)
    log = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log).tap { |logger| logger.level = level }
    yield
    log.string
  ensure
    Rails.logger = original
  end
end
