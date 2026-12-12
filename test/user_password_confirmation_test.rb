# frozen_string_literal: true

require 'test_helper'

# Password confirmation (AUTH-057, #36): one message per confirmation error. Rails reports a
# different confirmation, the create-time presence check a missing one; the gem's own callback
# speaks only when neither does (a password changed on an existing user with no confirmation).
# The callback is lifecycle, not API: private, out of model_driven_api's a[methods] reach (host
# private ticket 6314).
class UserPasswordConfirmationTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  test 'the callback is private' do
    assert User.private_method_defined?(:check_password_and_confirmation_equal)
    assert_not User.public_method_defined?(:check_password_and_confirmation_equal)
  end

  test 'AUTH-057 a different confirmation gives one message' do
    user = User.new(email: 'mismatch@example.com', password: PASSWORD, password_confirmation: "#{PASSWORD}x")

    assert_not user.valid?
    assert_equal ["Confirm Password doesn't match Password"], user.errors.full_messages
  end

  test 'AUTH-057 a missing confirmation on create gives one message' do
    user = User.new(email: 'missing@example.com', password: PASSWORD)

    assert_not user.valid?
    assert_equal ["Confirm Password can't be blank"], user.errors.full_messages
  end

  test 'AUTH-057 a password changed without confirmation on an existing user is refused once' do
    user = User.create!(email: 'existing@example.com', password: PASSWORD, password_confirmation: PASSWORD)
    user = User.find(user.id)
    user.password = 'Other-Pass-123!'

    assert_not user.valid?
    assert_equal ['Password passwords must match'], user.errors.full_messages
  end

  test 'a password equal to its confirmation passes' do
    user = User.new(email: 'match@example.com', password: PASSWORD, password_confirmation: PASSWORD)

    assert user.valid?, user.errors.full_messages.to_sentence
  end
end
