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

  test 'AUTH-031 a user without roles, or no user, gets no rule from the base' do
    plain = user('plain@example.com')

    assert_empty Ability.new(plain).send(:rules)
    assert Ability.new(plain).cannot?(:read, plain)
    assert_empty Ability.new(nil).send(:rules)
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

  test 'AUTH-035 a predicate is can or cannot, an action is lowercase' do
    assert Predicate.new(name: 'can').valid?
    assert Predicate.new(name: 'cannot').valid?
    assert_not Predicate.new(name: 'foo').valid?
    assert_not Predicate.new(name: 'Can').valid?
    assert Action.new(name: 'bulk_delete').valid?
    assert_not Action.new(name: 'Read').valid?
  end

  test 'AUTH-035 a stored permission with another predicate is skipped and logged, never raised' do
    reader = user('reader@example.com')
    weird = permission('can', 'read', 'user')
    weird.predicate.update_column(:name, 'foo')
    reader.roles << role('weird', weird, permission('can', 'read', 'role'))
    log = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)

    ability = Ability.new(reader)

    assert ability.cannot?(:read, User)
    assert ability.can?(:read, Role)
    assert_match(
      /Permission #{weird.id} skipped: predicate "foo" is not can or cannot \(action "read", target "user"\)/, log.string
    )
  ensure
    Rails.logger = original
  end

  private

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
