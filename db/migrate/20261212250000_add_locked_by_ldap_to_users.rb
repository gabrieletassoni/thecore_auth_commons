# frozen_string_literal: true

# A lock the LDAP import set (the user left the directory or is disabled in AD), which the import
# lifts when the user comes back enabled; a lock set by hand is never lifted (AUTH-084, #50).
class AddLockedByLdapToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :locked_by_ldap, :boolean, default: false, null: false
  end
end
