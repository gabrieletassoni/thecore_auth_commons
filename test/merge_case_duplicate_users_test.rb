# frozen_string_literal: true

require 'test_helper'

# AUTH-052 (#33): users stored twice in different letter cases (an LDAP sign-in as Luigi@… next to
# luigi@…) are merged by a migration: the oldest stays, the copy's references move to it, the copy
# goes. host_notes stands for a host table referencing users, with a unique index on it.
class MergeCaseDuplicateUsersTest < ActiveSupport::TestCase
  PASSWORD = 'Local-Pass-123!'

  setup do
    ActiveRecord::Migration.suppress_messages do
      ActiveRecord::Migration.create_table(:host_notes) do |t|
        t.references :user, null: false, foreign_key: true
        t.string :kind
      end
      ActiveRecord::Migration.add_index :host_notes, [:user_id, :kind], unique: true
    end
    @note = Class.new(ApplicationRecord) { self.table_name = 'host_notes' }
  end

  test 'AUTH-052 the oldest user stays and gets the copy roles, admin flag and references' do
    kept = user('luigi@example.com')
    copy = user('Luigi@Example.com', admin: true)
    shared = Role.create!(name: 'shared')
    own = Role.create!(name: 'own')
    kept.roles << shared
    copy.roles << shared << own
    @note.create!(user_id: copy.id, kind: 'a')

    run_migration

    assert_not User.exists?(copy.id)
    kept.reload
    assert_equal %w[own shared], kept.roles.map(&:name).sort
    assert kept.admin?
    assert_equal [kept.id], @note.pluck(:user_id)
  end

  test 'AUTH-052 a reference that would break a unique index keeps the copy, and nothing fails' do
    kept = user('anna@example.com')
    copy = user(' ANNA@example.com')
    @note.create!(user_id: kept.id, kind: 'a')
    @note.create!(user_id: copy.id, kind: 'a')

    assert_nothing_raised { run_migration }

    assert User.exists?(copy.id), 'the copy stays while a row still references it'
    assert_equal [copy.id, kept.id].sort, @note.pluck(:user_id).sort
  end

  test 'AUTH-052 users with distinct emails are left alone' do
    users = [user('one@example.com'), user('two@example.com')]

    run_migration

    assert_equal users.map(&:id).sort, User.where(id: users.map(&:id)).pluck(:id).sort
  end

  private

  def user(email, admin: false)
    User.new(email: email, password: PASSWORD, password_confirmation: PASSWORD, admin: admin)
        .tap { |u| u.save!(validate: false) }
  end

  def run_migration
    require Dir[ThecoreAuthCommons::Engine.root.join('db/migrate/*_merge_case_duplicate_users.rb')].sole
    ActiveRecord::Migration.suppress_messages { MergeCaseDuplicateUsers.new.migrate(:up) }
  end
end
