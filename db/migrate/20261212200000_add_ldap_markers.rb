# frozen_string_literal: true

# What LDAP gave, so that LDAP can take it back when the user leaves the group (AUTH-095, AUTH-096;
# #34): role_users.ldap_server_id marks a link made from that server's groups (links that existed
# before stay hand-made, NULL); users.admin_granted_by_ldap marks an admin flag given by an admin
# group. Removing a server turns its links into hand-made ones (ON DELETE SET NULL).
class AddLdapMarkers < ActiveRecord::Migration[8.1]
  def change
    add_reference :role_users, :ldap_server, foreign_key: { on_delete: :nullify }, null: true, if_not_exists: true
    add_column :users, :admin_granted_by_ldap, :boolean, default: false, null: false, if_not_exists: true
  end
end
