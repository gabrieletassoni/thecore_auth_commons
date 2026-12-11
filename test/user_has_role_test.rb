# frozen_string_literal: true

require 'test_helper'

# User#has_role? answers whether the user has a Role with that name, given as a String or a
# Symbol (#14: it compared Role records with a String, so it was false for every role).
class UserHasRoleTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  setup do
    @user = User.create!(email: 'worker@example.com', password: PASSWORD, password_confirmation: PASSWORD)
    @user.roles << Role.create!(name: 'supervisor')
    Role.create!(name: 'planner')
  end

  test 'AUTH-011 a role the user has answers true, by String or Symbol name' do
    assert @user.has_role?('supervisor')
    assert @user.has_role?(:supervisor)
  end

  test 'AUTH-011 the name matches in any letter case, as Role names are unique in any case' do
    assert @user.has_role?('Supervisor')
    assert @user.has_role?(:SUPERVISOR)
  end

  test 'AUTH-011 a near-miss name answers false' do
    assert_not @user.has_role?('super')
    assert_not @user.has_role?('supervisor ')
  end

  test 'AUTH-011 a role the user lacks answers false, even if it exists' do
    assert_not @user.has_role?('planner')
    assert_not @user.has_role?(:missing)
  end

  test 'AUTH-011 a user without roles answers false' do
    other = User.create!(email: 'other@example.com', password: PASSWORD, password_confirmation: PASSWORD)

    assert_not other.has_role?('supervisor')
  end
end
