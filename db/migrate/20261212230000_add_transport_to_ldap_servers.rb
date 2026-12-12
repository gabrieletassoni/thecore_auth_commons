# frozen_string_literal: true

# How to reach each LDAP server (AUTH-078, #43): plain, LDAPS without verification, LDAPS verified
# against the customer's CA (ca_certificate, PEM) or against the system CAs. Existing servers keep
# what use_ssl meant: true was LDAPS without verification.
class AddTransportToLdapServers < ActiveRecord::Migration[8.1]
  def up
    add_columns
    execute <<~SQL.squish
      UPDATE ldap_servers SET transport = CASE WHEN use_ssl THEN 'ldaps_unverified' ELSE 'plain' END
      WHERE transport IS NULL
    SQL
    change_table :ldap_servers, bulk: true do |t|
      t.change_default :transport, from: nil, to: 'plain'
      t.change_null :transport, false
    end
  end

  def down
    change_table :ldap_servers, bulk: true do |t|
      t.remove :ca_certificate, :transport
    end
  end

  private

  def add_columns
    change_table :ldap_servers, bulk: true do |t|
      t.string :transport
      t.text :ca_certificate
    end
  end
end
