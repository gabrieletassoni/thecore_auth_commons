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

  private

  def user(email, admin: false)
    User.create!(email: email, password: PASSWORD, password_confirmation: PASSWORD, admin: admin)
  end
end
