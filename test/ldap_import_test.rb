# frozen_string_literal: true

require 'test_helper'
require_relative 'support/fake_ldap'
require_relative 'support/local_ldap_server'

# Seam "LDAP user import": ThecoreAuthCommons.import_ldap_users_task (AUTH-081..086), against the
# fake directory at ldap.fake.
class LdapImportTest < ActiveSupport::TestCase
  include FakeLdap

  setup do
    FakeNetLdap.entries = []
    FakeNetLdap.filters = []
    FakeNetLdap.search_args = []
    FakeNetLdap.result_code = 0
  end

  test 'AUTH-083 an unreachable server is reported and the next one imported' do
    unreachable = ldap_server('127.0.0.1', priority: 1, port: 1)
    ldap_server('ldap.fake', priority: 2)
    FakeNetLdap.entries = [entry('anna@example.com')]

    output = capture_output { ThecoreAuthCommons.import_ldap_users_task }

    assert User.exists?(email: 'anna@example.com')
    assert_match(/LDAP server #{unreachable.id} \(127\.0\.0\.1:1\) failed: Errno::ECONNREFUSED/, output)
  end

  test 'AUTH-083 the import fails only when every server failed' do
    ldap_server('127.0.0.1', priority: 1, port: 1)

    error = assert_raises(ThecoreAuthCommons::LdapImportFailed) { capture_output { ThecoreAuthCommons.import_ldap_users_task } }
    assert_equal 'every LDAP server failed', error.message
  end

  test 'AUTH-085 the output gives counts and servers, never an email' do
    server = ldap_server('ldap.fake', priority: 1)
    FakeNetLdap.entries = [entry('anna@example.com'), entry('bob@example.com'), entry('')]

    output = capture_output { ThecoreAuthCommons.import_ldap_users_task }

    assert_includes output, "LDAP server #{server.id} (ldap.fake:389): 2 imported, 0 not saved, 1 skipped"
    assert_no_match(/anna|bob/, output)
  end

  test 'AUTH-086 a truncated search is a failure for that server' do
    server = ldap_server('ldap.fake', priority: 1)
    FakeNetLdap.entries = [entry('anna@example.com')]
    FakeNetLdap.result_code = 4

    out = StringIO.new
    assert_raises(ThecoreAuthCommons::LdapImportFailed) { Ldap::Importer.new(out: out).run }
    assert_includes out.string,
                    "LDAP server #{server.id} (ldap.fake:389) failed: search incomplete (4 Size Limit Exceeded)"
  end

  test 'AUTH-084 users the server no longer returns, or disabled in AD, are locked; others untouched' do
    server = ldap_server('ldap.fake', priority: 1)
    FakeNetLdap.entries = [entry('gone@example.com'), entry('off@example.com'), entry('stay@example.com')]
    capture_output { ThecoreAuthCommons.import_ldap_users_task }
    local = local_user('local@example.com')
    FakeNetLdap.entries = [entry('off@example.com', userAccountControl: '514'), entry('stay@example.com'),
                           entry('never@example.com', userAccountControl: '514')]

    output = capture_output { ThecoreAuthCommons.import_ldap_users_task }

    assert_equal({ 'gone@example.com' => true, 'off@example.com' => true, 'stay@example.com' => false,
                   'local@example.com' => false },
                 User.where(email: %w[gone@example.com off@example.com stay@example.com local@example.com])
                     .pluck(:email, :locked).to_h)
    assert_not User.exists?(email: 'never@example.com'), 'a disabled account is not created'
    assert User.find_by(email: 'gone@example.com').locked_by_ldap?
    assert_not local.reload.locked?
    assert_includes output,
                    "LDAP server #{server.id} (ldap.fake:389): 2 imported, 0 not saved, 1 skipped, 2 locked, 0 unlocked"
  end

  test 'AUTH-084 a user the import locked is unlocked when it comes back enabled, a hand lock stays' do
    ldap_server('ldap.fake', priority: 1)
    FakeNetLdap.entries = [entry('back@example.com'), entry('hand@example.com')]
    capture_output { ThecoreAuthCommons.import_ldap_users_task }
    FakeNetLdap.entries = []
    capture_output { ThecoreAuthCommons.import_ldap_users_task }
    hand = User.find_by!(email: 'hand@example.com')
    hand.update_columns(locked_by_ldap: false) # rubocop:disable Rails/SkipsModelValidations -- locked by an admin
    FakeNetLdap.entries = [entry('back@example.com'), entry('hand@example.com')]

    capture_output { ThecoreAuthCommons.import_ldap_users_task }

    assert_not User.find_by!(email: 'back@example.com').locked?
    assert hand.reload.locked?
  end

  test 'AUTH-084 an incomplete search locks nobody' do
    ldap_server('ldap.fake', priority: 1)
    FakeNetLdap.entries = [entry('anna@example.com')]
    capture_output { ThecoreAuthCommons.import_ldap_users_task }
    FakeNetLdap.entries = []
    FakeNetLdap.result_code = 4

    assert_raises(ThecoreAuthCommons::LdapImportFailed) { capture_output { ThecoreAuthCommons.import_ldap_users_task } }
    assert_not User.find_by!(email: 'anna@example.com').locked?
  end

  test 'AUTH-084 the last unlocked admin is never locked, and that is reported' do
    ldap_server('ldap.fake', priority: 1)
    FakeNetLdap.entries = [entry('boss@example.com', groups: ['CN=Domain Admins,DC=x'])]
    capture_output { ThecoreAuthCommons.import_ldap_users_task }
    FakeNetLdap.entries = []

    output = capture_output { ThecoreAuthCommons.import_ldap_users_task }

    boss = User.find_by!(email: 'boss@example.com')
    assert boss.admin?
    assert_not boss.locked?
    assert_includes output, "user #{boss.id} not locked: it is the last unlocked admin"
  end

  private

  def local_user(email)
    User.create!(email: email, password: 'Local-Pass-123!', password_confirmation: 'Local-Pass-123!')
  end

  def capture_output(&)
    capture_io(&).first
  end
end
