# frozen_string_literal: true

require 'test_helper'
require_relative 'support/local_ldap_server'

# AUTH-078 (#43): each LDAP server says how to reach it; every caller (sign-in, import,
# test_connection) builds its connection from LdapServer#ldap. Checked with test_connection against
# a local server, in clear or over TLS.
class LdapTransportTest < ActiveSupport::TestCase
  PKI = LocalLdapServer.pki(%w[localhost 127.0.0.1])

  teardown { @local&.stop }

  test 'AUTH-078 plain LDAP binds in clear' do
    @local = LocalLdapServer.new

    assert_predicate server('plain').test_connection, :success?
  end

  test 'AUTH-078 LDAPS without verification accepts any certificate' do
    @local = LocalLdapServer.new(tls: PKI)

    assert_predicate server('ldaps_unverified').test_connection, :success?
  end

  test "AUTH-078 LDAPS with the customer's CA accepts a certificate it signed for the host" do
    @local = LocalLdapServer.new(tls: PKI)

    assert_predicate server('ldaps_customer_ca', ca_certificate: PKI[:ca].to_pem).test_connection, :success?
  end

  test "AUTH-078 LDAPS with the customer's CA refuses another CA's certificate and another host's" do
    @local = LocalLdapServer.new(tls: PKI)
    other_ca = LocalLdapServer.pki(%w[localhost])[:ca].to_pem
    wrong_host = LocalLdapServer.pki(%w[other.example])

    refused = server('ldaps_customer_ca', ca_certificate: other_ca).test_connection
    assert_not refused.success?
    assert_match(/certificate verify failed/, refused.message)

    @local.stop
    @local = LocalLdapServer.new(tls: wrong_host)
    assert_not server('ldaps_customer_ca', ca_certificate: wrong_host[:ca].to_pem).test_connection.success?
  end

  test 'AUTH-078 LDAPS with the system CAs refuses a certificate no public CA signed' do
    @local = LocalLdapServer.new(tls: PKI)

    result = server('ldaps_system_ca').test_connection
    assert_not result.success?
    assert_match(/certificate verify failed/, result.message)
  end

  test "AUTH-078 the customer's CA is required, as a PEM certificate, for that transport" do
    assert_not server('ldaps_customer_ca').valid?
    assert_not server('ldaps_customer_ca', ca_certificate: 'not a certificate').valid?
    assert_not server('telnet').valid?
  end

  test 'AUTH-078 use_ssl follows the transport, and a client that sets only use_ssl gets the old meaning' do
    assert_equal [false, true], [server('plain').tap(&:valid?).use_ssl, server('ldaps_system_ca').tap(&:valid?).use_ssl]
    legacy = LdapServer.create!(host: 'legacy.example', base_dn: 'dc=x')
    legacy.update!(use_ssl: true)
    assert_equal 'ldaps_unverified', legacy.transport
    legacy.update!(use_ssl: false)
    assert_equal 'plain', legacy.transport
  end

  private

  def server(transport, **attributes)
    LdapServer.new(host: 'localhost', port: @local&.port || 389, base_dn: 'dc=x', admin_user: 'cn=admin',
                   admin_password: 's3cret', transport: transport, **attributes)
  end
end
