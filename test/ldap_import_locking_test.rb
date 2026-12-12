# frozen_string_literal: true

require 'test_helper'
require_relative 'support/ldap_import_case'

# AUTH-084 (#50): after a complete search the LDAP import locks the users who left the directory or
# are disabled in AD, and unlocks those it locked when they come back.
class LdapImportLockingTest < ActiveSupport::TestCase
  include LdapImportCase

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
end
