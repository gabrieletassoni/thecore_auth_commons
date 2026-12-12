# frozen_string_literal: true

require 'test_helper'

# Predicate and Action names, and what Ability.new does with a bad stored one (AUTH-035).
class PermissionVocabularyTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  test 'AUTH-035 a predicate is can or cannot, an action is lowercase' do
    assert Predicate.new(name: 'can').valid?
    assert Predicate.new(name: 'cannot').valid?
    assert_not Predicate.new(name: 'foo').valid?
    assert_not Predicate.new(name: 'Can').valid?
    assert Action.new(name: 'bulk_delete').valid?
    assert_not Action.new(name: 'Read').valid?
  end

  test 'AUTH-035 a stored permission with another predicate is skipped and logged, never raised' do
    reader = user('reader@example.com')
    weird = permission('can', 'read', 'user')
    # A row stored before Predicate validated its name.
    weird.predicate.update_column(:name, 'foo') # rubocop:disable Rails/SkipsModelValidations
    reader.roles << role('weird', weird, permission('can', 'read', 'role'))
    log = StringIO.new
    original = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)

    ability = Ability.new(reader)

    assert ability.cannot?(:read, User)
    assert ability.can?(:read, Role)
    expected = %(Permission #{weird.id} skipped: predicate "foo" is not can or cannot (action "read", target "user"))
    assert_includes log.string, expected
  ensure
    Rails.logger = original
  end

  test 'AUTH-041 a permission reads as predicate, action and target, translated' do
    update_users = permission('can', 'update', 'user')

    assert_equal 'Can Update Users', update_users.display_name
    assert_equal 'Can Manage Time Table', permission('can', 'manage', 'time_table').display_name
    assert_equal 'Cannot Foo Bar All', permission('cannot', 'foo_bar', 'all').display_name
    assert_equal 'Può Modificare Utenti', I18n.with_locale(:it) { update_users.display_name }
  end

  private

  def user(email, admin: false)
    User.create!(email: email, password: PASSWORD, password_confirmation: PASSWORD, admin: admin)
  end

  def role(name, *permissions)
    Role.create!(name: name).tap { |r| permissions.each { |p| r.permissions << p } }
  end

  def permission(predicate, action, target)
    Permission.create!(
      predicate: Predicate.find_or_create_by!(name: predicate),
      action: Action.find_or_create_by!(name: action),
      target: Target.find_or_create_by!(name: target)
    )
  end
end
