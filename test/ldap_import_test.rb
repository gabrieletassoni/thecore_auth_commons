# frozen_string_literal: true

require 'test_helper'
require_relative 'support/ldap_import_case'

# Seam "LDAP user import": ThecoreAuthCommons.import_ldap_users_task (AUTH-081..086), against the
# fake directory at ldap.fake.
class LdapImportTest < ActiveSupport::TestCase
  include LdapImportCase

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

    error = assert_raises(ThecoreAuthCommons::LdapImportFailed) do
      capture_output { ThecoreAuthCommons.import_ldap_users_task }
    end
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

  test 'AUTH-082 every server by priority, its base DN searched for the auth field, each entry aligned' do
    second = ldap_server('ldap.fake', priority: 2)
    first = LdapServer.create!(host: 'ldap.fake', port: 3890, priority: 1, base_dn: 'dc=first', admin_user: 'cn=admin',
                               admin_password: 's3cret', auth_field: 'userPrincipalName')
    FakeNetLdap.entries = [entry('anna@example.com', groups: ['CN=Staff,DC=x'], userPrincipalName: 'anna@example.com')]

    imported = nil
    output = capture_output { imported = ThecoreAuthCommons.import_ldap_users_task }

    assert_equal [['dc=first', '(userPrincipalName=*)'], ['dc=example,dc=com', '(mail=*)']], FakeNetLdap.filters
    assert_equal 2, imported
    assert_equal ['Staff'], User.find_by!(email: 'anna@example.com').roles.map(&:name)
    assert_equal "ldap #{second.id}", User.find_by!(email: 'anna@example.com').auth_source
    assert_match(/\A== LDAP user import: 2 servers ==\n.*server #{first.id}.*server #{second.id}/m, output)
    assert_match(/== Done: 2 users imported ==\n\z/, output)
  end

  test 'AUTH-083 a refused admin bind fails that server' do
    server = ldap_server('ldap.fake', priority: 1)
    server.update!(admin_password: 'wrong')
    out = StringIO.new

    assert_raises(ThecoreAuthCommons::LdapImportFailed) { Ldap::Importer.new(out: out).run }
    assert_includes out.string, "LDAP server #{server.id} (ldap.fake:389) failed: admin bind refused"
  end
end
