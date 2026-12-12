# frozen_string_literal: true

require 'test_helper'

# Seam "Local and LDAP sign-in": POST /users/sign_in (AUTH-046..061). LDAP answers come from a
# stubbed Ldap::Authenticator#auth_on_single_server (no LDAP server in CI), except where a real
# unreachable address is the point.
class SignInTest < ActionDispatch::IntegrationTest
  PASSWORD = 'Local-Pass-123!'

  LDAP_PASSWORD = 'Ldap-Pass-1!'

  # The directory: a server named ldap.good answers the entries in DIRECTORY for LDAP_PASSWORD;
  # any other server is contacted for real.
  module FakeDirectory
    mattr_accessor :entries, default: {}

    def auth_on_single_server(server)
      return super unless server.host == 'ldap.good'

      entry = FakeDirectory.entries[email]
      entry if entry && password == LDAP_PASSWORD
    end
  end
  Ldap::Authenticator.prepend(FakeDirectory)

  setup do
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

  test 'AUTH-050 an unreachable LDAP server is logged and skipped, the next one signs the user in' do
    unreachable = ldap_server('127.0.0.1', priority: 1, port: 1)
    ldap_server('ldap.good', priority: 2)
    FakeDirectory.entries['luigi@example.com'] = entry('luigi@example.com')
    log = capture_log { sign_in('luigi@example.com', LDAP_PASSWORD) }

    assert_redirected_to '/'
    assert User.exists?(email: 'luigi@example.com')
    assert_match(/LDAP server #{unreachable.id} \(127\.0\.0\.1:1\) unreachable: /, log)
  end

  test 'AUTH-050 with only an unreachable LDAP server a wrong password gets 401' do
    ldap_server('127.0.0.1', priority: 1, port: 1)

    sign_in('mario@example.com', 'Wrong-Pass-1!')

    assert_response :unauthorized
  end

  test 'AUTH-061 the LDAP log names servers by id, host and port, never the password nor the email' do
    ldap_server('127.0.0.1', priority: 1, port: 1)
    good = ldap_server('ldap.good', priority: 2)
    FakeDirectory.entries['luigi@example.com'] = entry('luigi@example.com')
    log = capture_log(:debug) { sign_in('luigi@example.com', LDAP_PASSWORD) }

    assert_redirected_to '/'
    assert_match(/LDAP server #{good.id} \(ldap\.good:389\)/, log)
    assert_no_match(/s3cret/, log)
    assert_no_match(/luigi@example\.com/, log.lines.grep(/LDAP|Authentication/).join)
    assert_not_includes LdapServer.new(admin_password: 's3cret').inspect, 's3cret'
  end

  test 'AUTH-052 an LDAP sign-in in another letter case finds the same user' do
    ldap_server('ldap.good', priority: 1)
    FakeDirectory.entries['mario@example.com'] = entry('mario@example.com')

    sign_in(' Mario@Example.COM ', LDAP_PASSWORD)

    assert_redirected_to '/'
    assert_equal ['mario@example.com'], User.where('lower(email) = ?', 'mario@example.com').pluck(:email)
  end

  private

  def sign_in(email, password)
    post '/users/sign_in', params: { user: { email: email, password: password } }
  end

  def ldap_server(host, priority:, port: 389)
    LdapServer.create!(host: host, port: port, priority: priority, base_dn: 'dc=example,dc=com',
                       admin_user: 'cn=admin', admin_password: 's3cret', auth_field: 'mail')
  end

  def entry(email, groups: [], **attributes)
    Net::LDAP::Entry.new("cn=#{email},dc=example,dc=com").tap do |e|
      e[:mail] = [email]
      e[:memberOf] = groups
      attributes.each { |key, value| e[key] = Array(value) }
    end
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
