# frozen_string_literal: true

require 'test_helper'

# LdapServer fields and order (AUTH-072, AUTH-073; #44).
class LdapServerFieldsTest < ActiveSupport::TestCase
  test 'AUTH-072 host and base DN required, with the defaults' do
    server = LdapServer.new

    assert_not server.valid?
    assert_includes server.errors.full_messages, "Host can't be blank"
    assert_includes server.errors.full_messages, "Base DN can't be blank"
    assert_equal [389, 1, false, 'userPrincipalName'], server.values_at(:port, :priority, :use_ssl, :auth_field)
  end

  test 'AUTH-072 port 1..65535, an integer priority and an auth field are required' do
    [{ port: 0 }, { port: 65_536 }, { port: -5 }, { priority: nil }, { auth_field: '' }].each do |odd|
      assert_not server(**odd).valid?, odd.inspect
    end
    assert server(port: 636, priority: 0).valid?
  end

  test 'AUTH-072 host and base DN together are unique, the host in any letter case' do
    LdapServer.create!(host: 'dc1.company.local', base_dn: 'dc=company,dc=local')

    assert_not server(host: 'DC1.company.local', base_dn: 'dc=company,dc=local').valid?
    assert server(host: 'dc1.company.local', base_dn: 'dc=other,dc=local').valid?
  end

  test 'AUTH-073 servers come by priority, then by id' do
    b = LdapServer.create!(host: 'b', base_dn: 'dc=x', priority: 2)
    c = LdapServer.create!(host: 'c', base_dn: 'dc=x', priority: 1)
    a = LdapServer.create!(host: 'a', base_dn: 'dc=x', priority: 1)

    assert_equal [c, a, b].map(&:id), LdapServer.all.map(&:id)
  end

  private

  def server(**attributes)
    LdapServer.new({ host: 'h', base_dn: 'dc=x' }.merge(attributes))
  end
end
