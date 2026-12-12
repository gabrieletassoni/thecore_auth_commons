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
  test 'AUTH-042 a role shows its roles.<name> translation, a legacy top-level String, else its titleized name' do
    I18n.backend.store_translations(:en, roles: { pianificatore: 'Planner' }, legacy_role: 'Legacy')

    assert_equal 'Planner', Role.new(name: 'Pianificatore').display_name
    assert_equal 'Legacy', Role.new(name: 'Legacy Role').display_name
    assert_equal 'Admin', Role.new(name: 'admin').display_name
    assert_equal 'Pianificatore Senior', Role.new(name: 'Pianificatore Senior').display_name
  ensure
    I18n.reload!
  end
end
