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

  private

  def capture_output(&)
    capture_io(&).first
  end
end
