# frozen_string_literal: true

require 'test_helper'

# Self-editable User attributes (AUTH-098, #57): the attributes any signed-in user may change on
# their own record, registered by other ATOMs or the host (e.g. a SPOT ATOM registers plant_id).
class SelfEditableUserAttributesTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  setup do
    @registered = ThecoreAuthCommons.self_editable_user_attributes
    ThecoreAuthCommons.self_editable_user_attributes = []
    @me = user('me@example.com')
    @other = user('other@example.com')
  end

  teardown { ThecoreAuthCommons.self_editable_user_attributes = @registered }

  test 'AUTH-098 with nothing registered a user cannot update their own record' do
    ability = Ability.new(@me)

    assert ability.cannot?(:update, @me)
    assert ability.cannot?(:update, @me, :plant_id)
  end

  test 'AUTH-098 a registered attribute is updatable on the own record only, no other attribute' do
    ThecoreAuthCommons.allow_self_edit(:plant_id)
    ability = Ability.new(@me)

    assert ability.can?(:update, @me, :plant_id)
    assert ability.cannot?(:update, @me, :email)
    assert ability.cannot?(:update, @other, :plant_id)
    assert ability.cannot?(:read, @other)
    assert_equal %w[plant_id], ThecoreAuthCommons.self_editable_user_attributes
  end

  test 'AUTH-098 registering twice keeps one entry, strings and symbols alike' do
    ThecoreAuthCommons.allow_self_edit(:plant_id)
    ThecoreAuthCommons.allow_self_edit('plant_id', :name)

    assert_equal %w[plant_id name], ThecoreAuthCommons.self_editable_user_attributes
  end

  test 'AUTH-098 privilege, identity and secret attributes can never be registered' do
    [:email, :admin, :locked, :roles, :role_ids, :encrypted_password, :reset_password_token, :auth_source,
     :admin_granted_by_ldap, :locked_by_ldap, :oauth_provider, :oauth_uid, :failed_attempts, :unlock_token,
     :id].each do |attribute|
      assert_raises(ArgumentError, attribute.to_s) { ThecoreAuthCommons.allow_self_edit(attribute) }
    end
    assert_empty ThecoreAuthCommons.self_editable_user_attributes
  end

  test 'AUTH-098 an admin still manages every user' do
    ThecoreAuthCommons.allow_self_edit(:plant_id)
    admin = user('admin@example.com', admin: true)

    assert Ability.new(admin).can?(:update, @other, :email)
  end

  private

  def user(email, admin: false)
    User.create!(email: email, password: PASSWORD, password_confirmation: PASSWORD, admin: admin)
  end
end
