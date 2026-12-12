# frozen_string_literal: true

require 'test_helper'

# AUTH-097 (#56): log tables (every model whose class name ends in Log) are for admins only, in
# RailsAdmin and through the API, whatever a role grants.
class LogTablesTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  # A host's log model. ActiveRecord::Base, not ApplicationRecord: the seeds turn ApplicationRecord's
  # subclasses into Targets (seed_vocabularies_test).
  class ImportLog < ActiveRecord::Base # rubocop:disable Rails/ApplicationRecord
    self.table_name = 'users'
  end

  # Named like a log but not one: only the Log suffix counts.
  class Catalog < ActiveRecord::Base # rubocop:disable Rails/ApplicationRecord
    self.table_name = 'users'
  end

  test 'AUTH-097 a role that manages all still cannot touch a log table' do
    supervisor = user('supervisor@example.com')
    supervisor.roles << Role.create!(name: 'everything').tap { |r| r.permissions << permission('can', 'manage', 'all') }

    ability = Ability.new(supervisor)

    assert ability.cannot?(:read, ImportLog)
    assert ability.cannot?(:destroy, ImportLog)
    assert ability.can?(:read, Catalog)
    assert Ability.new(nil).cannot?(:read, ImportLog)
  end

  test 'AUTH-097 an admin reads and manages log tables' do
    assert Ability.new(user('admin@example.com', admin: true)).can?(:manage, ImportLog)
  end

  private

  def user(email, admin: false)
    User.create!(email: email, password: PASSWORD, password_confirmation: PASSWORD, admin: admin)
  end

  def permission(predicate, action, target)
    Permission.create!(predicate: Predicate.find_or_create_by!(name: predicate),
                       action: Action.find_or_create_by!(name: action), target: Target.find_or_create_by!(name: target))
  end
end
