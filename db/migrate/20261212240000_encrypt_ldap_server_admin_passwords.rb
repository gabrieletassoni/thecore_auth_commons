# frozen_string_literal: true

# LDAP admin passwords stored in clear before 3.16.0 are encrypted (AUTH-079, #46). Idempotent: an
# encrypted one is read and written back encrypted.
class EncryptLdapServerAdminPasswords < ActiveRecord::Migration[8.1]
  def up
    LdapServer.reset_column_information
    LdapServer.unscoped.where.not(admin_password: [nil, '']).find_each(&:encrypt)
  end

  def down; end
end
