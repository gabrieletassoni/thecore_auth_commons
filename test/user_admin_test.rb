# frozen_string_literal: true

require 'test_helper'

# The admin and locked invariants of User (AUTH-043..045).
class UserAdminTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  test "AUTH-043 the only admin can't stop being admin" do
    admin = user('admin@example.com', admin: true)

    assert_not admin.update(admin: false)
    assert_includes admin.errors.full_messages, 'Administrator? at least one user must be an administrator'
  end

  test 'AUTH-044 the last unlocked admin can not be locked, other users can' do
    admin = user('admin@example.com', admin: true)
    worker = user('worker@example.com')

    assert_not admin.update(locked: true)
    assert_includes admin.errors[:locked], 'at least one administrator must stay unlocked'
    assert worker.update(locked: true)
  end

  test 'AUTH-044 an admin can be locked while another admin stays unlocked' do
    admin = user('admin@example.com', admin: true)
    user('second@example.com', admin: true)

    assert admin.update(locked: true)
  end

  test 'AUTH-044 the refusal is translated' do
    admin = user('admin@example.com', admin: true)

    I18n.with_locale(:it) { admin.update(locked: true) }

    assert_includes admin.errors[:locked], 'almeno un amministratore deve restare sbloccato'
  end

  test 'AUTH-045 the last admin can not be destroyed, another admin can' do
    admin = user('admin@example.com', admin: true)
    admin.roles << Role.create!(name: 'staff')

    assert_not admin.destroy
    assert_includes admin.errors[:base], 'at least one user must be an administrator'
    assert User.exists?(admin.id)
    assert_equal ['staff'], admin.reload.roles.map(&:name), 'the refusal comes before the roles are destroyed'

    second = user('second@example.com', admin: true)
    assert second.destroy
  end

  private

  def user(email, admin: false)
    User.create!(email: email, password: PASSWORD, password_confirmation: PASSWORD, admin: admin)
  end
end
