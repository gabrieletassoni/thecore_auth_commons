# frozen_string_literal: true

require 'test_helper'

# A code reload in development replaces Ability with a fresh class (the host's own, with an empty
# initialize): the role layers must come back with it (AUTH-036).
class AbilityReloadTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  setup do
    @original = Object.send(:remove_const, :Ability)
    Object.const_set(:Ability, Class.new do
      include CanCan::Ability

      def initialize(user); end
    end)
  end

  teardown do
    Object.send(:remove_const, :Ability)
    Object.const_set(:Ability, @original)
  end

  test 'AUTH-036 after a reload the fresh Ability gets the layers again' do
    admin = User.create!(email: 'admin@example.com', password: PASSWORD, password_confirmation: PASSWORD, admin: true)

    Rails.application.reloader.prepare!

    assert Ability.new(admin).can?(:manage, :all)
  end
end
