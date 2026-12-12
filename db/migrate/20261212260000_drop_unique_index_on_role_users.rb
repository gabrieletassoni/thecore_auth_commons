# frozen_string_literal: true

# thecore_auth_commons 3.16.0 indexed role_users (role_id, user_id) as unique; hosts link a role to a
# user more than once (MyTask: one link per task type), so 3.16.1 drops it where it was created
# (AUTH-039).
class DropUniqueIndexOnRoleUsers < ActiveRecord::Migration[8.1]
  def up
    remove_index :role_users, [:role_id, :user_id], if_exists: true
  end

  def down; end
end
