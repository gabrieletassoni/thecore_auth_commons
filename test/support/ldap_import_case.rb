# frozen_string_literal: true

require_relative 'fake_ldap'

# The LDAP import tests: the fake directory reset before each test, the import's output captured.
module LdapImportCase
  include FakeLdap

  def self.included(base)
    base.setup do
      FakeNetLdap.entries = []
      FakeNetLdap.filters = []
      FakeNetLdap.search_args = []
      FakeNetLdap.result_code = 0
    end
  end

  def capture_output(&)
    capture_io(&).first
  end

  def local_user(email)
    User.create!(email: email, password: 'Local-Pass-123!', password_confirmation: 'Local-Pass-123!')
  end
end
