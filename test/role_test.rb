# frozen_string_literal: true

require 'test_helper'

class RoleTest < ActiveSupport::TestCase
  test 'AUTH-038 a role needs a name unique in any letter case' do
    Role.create!(name: 'dup')

    assert_not Role.new(name: '').valid?
    upper = Role.new(name: 'DUP')
    assert_not upper.valid?
    assert_includes upper.errors[:name], 'has already been taken'
    assert_includes ActiveRecord::Base.connection.indexes(:roles).select(&:unique).map(&:columns), ['name']
  end
end
