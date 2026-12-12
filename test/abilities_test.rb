# frozen_string_literal: true

require 'test_helper'

# Seam "Authorization, abilities and DB permissions": how Ability.new(user) is built (AUTH-030..036).
class AbilitiesTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  teardown do
    [:TestNoRoleRead, :TestNotAClass].each do |name|
      Abilities.send(:remove_const, name) if Abilities.const_defined?(name, false)
    end
  end

  test "AUTH-030 an admin manages all but creates no Action and doesn't destroy itself" do
    admin = user('admin@example.com', admin: true)
    other = user('other@example.com')
    action = Action.find_or_create_by!(name: 'read')
    ability = Ability.new(admin)

    assert ability.can?(:manage, :all)
    assert ability.cannot?(:create, Action)
    assert ability.can?(:update, action)
    assert ability.cannot?(:destroy, admin)
    assert ability.can?(:destroy, other)
  end

  test 'AUTH-031 a user without roles, or no user, is granted nothing' do
    plain = user('plain@example.com')

    assert_empty granting_rules(Ability.new(plain))
    assert Ability.new(plain).cannot?(:read, plain)
    assert_empty granting_rules(Ability.new(nil))
  end

  test 'AUTH-032 layers: base, other Abilities, role permissions, a role cannot beats the admin base' do
    admin = user('admin@example.com', admin: true)
    admin.roles << role('no_users', permission('cannot', 'read', 'user'))
    Abilities.const_set(:TestNotAClass, 42)

    ability = Ability.new(admin)

    assert ability.cannot?(:read, User)
    assert ability.can?(:read, Role)
  end

  test 'AUTH-033 role permissions apply in permission id order, whatever the role order' do
    manage_users = permission('can', 'manage', 'user')
    no_destroy = permission('cannot', 'destroy', 'user')
    no_update_roles = permission('cannot', 'update', 'role')
    manage_roles = permission('can', 'manage', 'role')
    worker = user('worker@example.com')
    worker.roles << role('second', no_destroy)
    worker.roles << role('first', manage_users)
    worker.roles << role('third', no_update_roles, manage_roles)

    ability = Ability.new(worker)

    assert ability.cannot?(:destroy, User)
    assert ability.can?(:update, User)
    assert ability.can?(:update, Role)
  end

  test 'AUTH-033 a permission added to a role applies from the next Ability' do
    worker = user('worker@example.com')
    group = role('readers')
    worker.roles << group
    assert Ability.new(worker).cannot?(:read, Role)

    group.permissions << permission('can', 'read', 'role')

    assert Ability.new(worker).can?(:read, Role)
  end

  test 'AUTH-034 a target names a model, else it is a Symbol' do
    {
      'user' => User, 'users' => User, 'User' => User, 'role_user' => RoleUser,
      'thecore_settings/setting' => ThecoreSettings::Setting,
      'all' => :all, 'dashboard' => :dashboard, 'nonexistent_thing' => :nonexistent_thing, 'file' => :file
    }.each_with_index do |(name, subject), i|
      reader = user("reader#{i}@example.com")
      reader.roles << role("reader#{i}", permission('can', 'read', name))

      assert Ability.new(reader).can?(:read, subject), "#{name} should grant read on #{subject.inspect}"
    end
  end

  test 'AUTH-040 nobody destroys an Action, not even an admin or a role that manages all' do
    action = Action.find_or_create_by!(name: 'read')
    admin = user('admin@example.com', admin: true)
    everything = user('everything@example.com')
    everything.roles << role('everything', permission('can', 'manage', 'all'))

    [admin, everything].each do |someone|
      ability = Ability.new(someone)
      assert ability.cannot?(:destroy, action), someone.email
      assert ability.cannot?(:create, Action), someone.email
      assert ability.can?(:update, action), someone.email
    end
  end

  private

  # The can rules: the final cannot rules (FinalAbilities) are there for everybody.
  def granting_rules(ability)
    ability.send(:rules).select(&:base_behavior)
  end

  def user(email, admin: false)
    User.create!(email: email, password: PASSWORD, password_confirmation: PASSWORD, admin: admin)
  end

  def role(name, *permissions)
    Role.create!(name: name).tap { |r| permissions.each { |p| r.permissions << p } }
  end

  def permission(predicate, action, target)
    Permission.create!(
      predicate: Predicate.find_or_create_by!(name: predicate),
      action: Action.find_or_create_by!(name: action),
      target: Target.find_or_create_by!(name: target)
    )
  end
end
