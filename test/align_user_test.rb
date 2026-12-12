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

  test 'AUTH-095 the roles LDAP links follow the groups, hand-made links stay' do
    hand_made = Role.create!(name: 'hand_made')
    user = align('anna@example.com', groups: %w[Supervisors Hand_Made])
    assert_equal %w[Supervisors hand_made], user.reload.roles.map(&:name).sort

    manual = Role.create!(name: 'manual')
    user.roles << manual

    align('anna@example.com', groups: [])

    assert_equal %w[manual], user.reload.roles.map(&:name)
    assert_not RoleUser.exists?(user: user, role: hand_made), 'linked by LDAP, removed with the group'
  end

  test 'AUTH-095 a link that existed before LDAP managed it stays when the group goes' do
    existing = Role.create!(name: 'Supervisors')
    user = local_user('anna@example.com')
    user.roles << existing

    align('anna@example.com', groups: %w[Supervisors])
    align('anna@example.com', groups: [])

    assert_equal ['Supervisors'], user.reload.roles.map(&:name)
  end

  test 'AUTH-096 admin given by an admin group is taken back when the user leaves it' do
    keep_another_admin
    user = align('anna@example.com', groups: ['Domain Admins'])
    assert user.reload.admin?

    align('anna@example.com', groups: [])

    assert_not user.reload.admin?
  end

  test 'AUTH-096 an admin made by hand stays admin outside the admin groups' do
    user = local_user('boss@example.com', admin: true)

    align('boss@example.com', groups: ['Domain Admins'])
    align('boss@example.com', groups: [])

    assert user.reload.admin?
  end

  test 'AUTH-096 the last admin keeps admin even when LDAP gave it, and the refusal is logged' do
    user = align('anna@example.com', groups: ['Domain Admins'])
    log = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)

    align('anna@example.com', groups: [])

    assert user.reload.admin?
    assert_includes log.string, "LDAP: user #{user.id} keeps admin: it is the last admin"
  ensure
    Rails.logger = original
  end

  private

  def align(email, groups:)
    ThecoreAuthCommons.align_user(email, entry(email, groups: groups.map { |g| "CN=#{g},OU=G,DC=x" }), @server)
  end

  def keep_another_admin
    local_user('first@example.com', admin: true)
  end

  def local_user(email, admin: false)
    User.create!(email: email, password: 'Local-Pass-123!', password_confirmation: 'Local-Pass-123!', admin: admin)
  end

  def entry(email, groups: [], **attributes)
    Net::LDAP::Entry.new("cn=#{email},dc=example,dc=com").tap do |e|
      e[:mail] = [email]
      e[:memberOf] = groups
      attributes.each { |key, value| e[key] = Array(value) }
    end
  end
end
