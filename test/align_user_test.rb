# frozen_string_literal: true

require 'test_helper'

# ThecoreAuthCommons.align_user: the user record behind an LDAP sign-in or import (AUTH-051..056).
class AlignUserTest < ActiveSupport::TestCase
  setup do
    @server = LdapServer.create!(host: 'ldap.example.com', base_dn: 'dc=example,dc=com', auth_field: 'mail')
  end

  test 'AUTH-055 a group differing from a role only in letter case links that role' do
    planner = Role.create!(name: 'planner')

    anna = entry('anna@example.com', groups: ['CN=Planner,OU=G,DC=x'])
    user = ThecoreAuthCommons.align_user('anna@example.com', anna, @server)

    assert_equal [planner.id], user.reload.roles.map(&:id)
    assert_equal 1, Role.where('lower(name) = ?', 'planner').count
  end

  test 'AUTH-056 a blank email gives no user' do
    ['', '  ', nil].each do |email|
      assert_nil ThecoreAuthCommons.align_user(email, entry('x@example.com'), @server)
    end
    assert_not User.exists?(email: '')
  end

  private

  def entry(email, groups: [], **attributes)
    Net::LDAP::Entry.new("cn=#{email},dc=example,dc=com").tap do |e|
      e[:mail] = [email]
      e[:memberOf] = groups
      attributes.each { |key, value| e[key] = Array(value) }
    end
  end
end
