# frozen_string_literal: true

require 'test_helper'

# Ability.new layers: Abilities::ThecoreAuthCommons, every other Abilities::*, the user's role
# permissions from the database, then every FinalAbilities::* (#36 of thecore_ui_rails_admin):
# a gem's rules there hold whatever the roles grant.
class FinalAbilitiesTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  # A gem's rule that the roles may not lift: nobody destroys a Role.
  class NoRoleDestroy
    include CanCan::Ability

    def initialize(_user)
      cannot :destroy, Role
    end
  end

  # A later final rule that grants it back.
  class RoleDestroyAllowed
    include CanCan::Ability

    def initialize(_user)
      can :destroy, Role
    end
  end

  setup do
    @user = User.create!(email: 'worker@example.com', password: PASSWORD, password_confirmation: PASSWORD)
    @user.roles << role_with_permission('can', 'manage', 'all')
  end

  teardown do
    { FinalAbilities => [:ZzAllow, :NoRoleDestroy], Abilities => [:NoRoleDestroy] }.each do |namespace, names|
      names.each { |name| namespace.send(:remove_const, name) if namespace.const_defined?(name, false) }
    end
  end

  test 'AUTH-029 a FinalAbilities rule holds over a role permission' do
    FinalAbilities.const_set(:NoRoleDestroy, NoRoleDestroy)

    ability = Ability.new(@user)

    assert ability.cannot?(:destroy, Role)
    assert ability.can?(:update, Role)
  end

  test 'AUTH-029 FinalAbilities classes are merged in name order' do
    FinalAbilities.const_set(:ZzAllow, RoleDestroyAllowed)
    FinalAbilities.const_set(:NoRoleDestroy, NoRoleDestroy)

    assert Ability.new(@user).can?(:destroy, Role), 'ZzAllow comes after NoRoleDestroy, so it wins'
  end

  test 'AUTH-029 with no FinalAbilities class the role permissions still come last' do
    Abilities.const_set(:NoRoleDestroy, NoRoleDestroy)

    assert Ability.new(@user).can?(:destroy, Role)
  end

  private

  def role_with_permission(predicate, action, target)
    Role.create!(name: 'everything').tap do |role|
      role.permissions << Permission.create!(
        predicate: Predicate.find_or_create_by!(name: predicate),
        action: Action.find_or_create_by!(name: action),
        target: Target.find_or_create_by!(name: target)
      )
    end
  end
end
