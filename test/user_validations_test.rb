# frozen_string_literal: true

require 'test_helper'

# User's email rules, session timeout and password check (AUTH-057..060).
class UserValidationsTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  test 'AUTH-057 password length and content' do
    { 'Ab1!' => 'Password is too short (minimum is 8 characters)',
      'Abcdefg1' => 'Password must contain at least one uppercase letter, one lowercase letter, one number and ' \
                    'one special character',
      "A1!#{'a' * 126}" => 'Password is too long (maximum is 128 characters)' }.each do |password, message|
      assert_includes errors_for(password: password), message
    end
    assert_empty errors_for(password: 'Abcdef1!')
  end

  test 'AUTH-058 email required, unique in any case, with a letters-only TLD' do
    User.create!(email: 'mario@example.com', password: PASSWORD, password_confirmation: PASSWORD)

    assert_includes errors_for(email: 'MARIO@example.com'), 'Email has already been taken'
    assert_includes errors_for(email: ''), "Email can't be blank"
    %w[a@b.c a@localhost].each { |email| assert_includes errors_for(email: email), 'Email is invalid' }
    %w[a@b.co a@b.co.uk a+b@x.io].each { |email| assert_empty errors_for(email: email) }
  end

  test 'AUTH-059 an idle web session ends after 31 minutes by default' do
    assert_equal 31.minutes, User.timeout_in
  end

  test 'AUTH-060 authenticate returns the user for the right password, nil otherwise' do
    user = User.create!(email: 'mario@example.com', password: PASSWORD, password_confirmation: PASSWORD)

    assert_equal user, user.authenticate(PASSWORD)
    assert_nil user.authenticate('Wrong-Pass-1!')
  end

  private

  def errors_for(email: 'someone@example.com', password: PASSWORD)
    User.new(email: email, password: password, password_confirmation: password).tap(&:valid?).errors.full_messages
  end
end
