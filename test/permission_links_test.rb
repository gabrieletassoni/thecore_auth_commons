# frozen_string_literal: true

require 'test_helper'

# Permission rows and the role links, unique in the database (AUTH-037, AUTH-039; #25). The
# migration tests drop the indexes inside the test's transaction (PostgreSQL DDL is transactional),
# store duplicates as older versions could, then run the migration.
class PermissionLinksTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'
  INDEXES = {
    permissions: [:predicate_id, :action_id, :target_id],
    role_users: [:role_id, :user_id],
    permission_roles: [:role_id, :permission_id]
  }.freeze

  setup do
    @user = User.create!(email: 'worker@example.com', password: PASSWORD, password_confirmation: PASSWORD)
    @role = Role.create!(name: 'workers')
  end

  test 'AUTH-037 a second permission with the same predicate, action and target is refused' do
    permission('can', 'read', 'user')

    duplicate = Permission.new(permission_attributes('can', 'read', 'user'))
    assert_not duplicate.valid?
    assert_includes duplicate.errors.full_messages, 'Predicate has already been taken'
    assert_raises(ActiveRecord::RecordNotUnique) { duplicate.save!(validate: false) }
  end

  test 'AUTH-039 a role linked twice to a user is a validation error, and refused by the database' do
    @user.roles << @role

    assert_raises(ActiveRecord::RecordInvalid) { @user.roles << @role }
    assert_raises(ActiveRecord::RecordNotUnique) { RoleUser.new(user: @user, role: @role).save!(validate: false) }
    assert_equal 1, RoleUser.where(user: @user, role: @role).count
  end

  test 'AUTH-039 a permission linked twice to a role is a validation error, and refused by the database' do
    readers = permission('can', 'read', 'user')
    @role.permissions << readers

    assert_raises(ActiveRecord::RecordInvalid) { @role.permissions << readers }
    assert_raises(ActiveRecord::RecordNotUnique) do
      PermissionRole.new(role: @role, permission: readers).save!(validate: false)
    end
  end

  test 'AUTH-037 AUTH-039 the migration merges duplicate permissions and removes duplicate links' do
    drop_indexes
    kept = permission('can', 'read', 'user')
    copy = Permission.new(permission_attributes('can', 'read', 'user')).tap { |p| p.save!(validate: false) }
    other_role = Role.create!(name: 'others')
    PermissionRole.new(role: @role, permission: kept).save!(validate: false)
    PermissionRole.new(role: @role, permission: copy).save!(validate: false)
    PermissionRole.new(role: other_role, permission: copy).save!(validate: false)
    2.times { RoleUser.new(user: @user, role: @role).save!(validate: false) }

    run_migration

    assert_equal [kept.id], Permission.pluck(:id)
    assert_equal [[@role.id, kept.id], [other_role.id, kept.id]].sort,
                 PermissionRole.pluck(:role_id, :permission_id).sort
    assert_equal 1, RoleUser.where(user: @user, role: @role).count
    INDEXES.each { |table, columns| assert unique_index?(table, columns), "#{table} #{columns}" }
  end

  test 'AUTH-037 AUTH-039 the migration runs again where the indexes exist' do
    assert_nothing_raised { run_migration }
  end

  test 'AUTH-040 destroying a vocabulary row, a role, a permission or a user takes its dependants' do
    readers = permission('can', 'read', 'user')
    writers = permission('cannot', 'update', 'role')
    @role.permissions << readers << writers
    @user.roles << @role

    Predicate.find_by!(name: 'cannot').destroy
    assert_equal [readers.id], Permission.pluck(:id)
    assert_equal [readers.id], PermissionRole.pluck(:permission_id)

    readers.destroy
    assert_empty PermissionRole.all

    other = permission('can', 'read', 'role')
    @role.permissions << other
    @role.destroy
    assert_empty RoleUser.all
    assert_empty PermissionRole.all
    assert Permission.exists?(other.id)

    @user.roles << Role.create!(name: 'again')
    @user.destroy
    assert_empty RoleUser.all
  end

  private

  def drop_indexes
    INDEXES.each { |table, columns| ActiveRecord::Base.connection.remove_index(table, columns, if_exists: true) }
  end

  def run_migration
    require Dir[ThecoreAuthCommons::Engine.root.join('db/migrate/*_add_unique_indexes_to_permission_links.rb')].sole
    ActiveRecord::Migration.suppress_messages { AddUniqueIndexesToPermissionLinks.new.migrate(:up) }
  end

  def unique_index?(table, columns)
    ActiveRecord::Base.connection.indexes(table).any? { |i| i.unique && i.columns == columns.map(&:to_s) }
  end

  def permission(predicate, action, target)
    Permission.create!(permission_attributes(predicate, action, target))
  end

  def permission_attributes(predicate, action, target)
    { predicate: Predicate.find_or_create_by!(name: predicate), action: Action.find_or_create_by!(name: action),
      target: Target.find_or_create_by!(name: target) }
  end
end
