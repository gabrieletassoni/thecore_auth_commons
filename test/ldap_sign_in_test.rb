# frozen_string_literal: true

require 'test_helper'
require_relative 'support/fake_ldap'

# Seam "Local and LDAP sign-in", its LDAP half: POST /users/sign_in when LDAP answers
# (AUTH-049..061). LDAP answers come from the fake directories of support/fake_ldap.rb (no LDAP
# server in CI), except where a real unreachable address is the point.
class LdapSignInTest < ActionDispatch::IntegrationTest
  include FakeLdap

  PASSWORD = 'Local-Pass-123!'

  setup do
    FakeNetLdap.entries = []
    FakeNetLdap.filters = []
    @mario = User.create!(email: 'mario@example.com', password: PASSWORD, password_confirmation: PASSWORD)
    FakeDirectory.entries = {}
  end

  teardown { FakeDirectory.entries = {} }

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

  test 'AUTH-049 LDAP binds as admin, searches the auth field and binds as the entry with the password' do
    server = ldap_server('ldap.fake', priority: 1)
    FakeNetLdap.entries = [entry('luigi@example.com')]

    sign_in('luigi@example.com', LDAP_PASSWORD)

    assert_redirected_to '/'
    assert_equal [['dc=example,dc=com', '(mail=luigi@example.com)']], FakeNetLdap.filters
    assert_equal "ldap #{server.id}", User.find_by(email: 'luigi@example.com').auth_source
  end

  test 'AUTH-049 a wrong LDAP password, or a blank one, signs nobody in' do
    ldap_server('ldap.fake', priority: 1)
    FakeNetLdap.entries = [entry('luigi@example.com')]

    sign_in('luigi@example.com', 'Wrong-Pass-1!')
    assert_response :unauthorized
    FakeNetLdap.filters = []
    sign_in('luigi@example.com', '')

    assert_response :unauthorized
    assert_empty FakeNetLdap.filters, 'a blank password never reaches LDAP'
    assert_not User.exists?(email: 'luigi@example.com')
  end

  test 'AUTH-049 a refused admin bind on a server signs nobody in through it' do
    ldap_server('ldap.fake', priority: 1).update!(admin_password: 'wrong')
    FakeNetLdap.entries = [entry('luigi@example.com')]

    sign_in('luigi@example.com', LDAP_PASSWORD)

    assert_response :unauthorized
    assert_empty FakeNetLdap.filters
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
