# frozen_string_literal: true

# One permission per predicate, action and target, one link per role and permission, enforced by
# the database (AUTH-037, AUTH-039; #25): the validations alone let concurrent saves (and older
# versions, which had none on the links) store duplicates. role_users is left alone: hosts add
# columns to it (MyTask's task_type_id: one link per task type), so a role may be linked to a user
# more than once (3.16.1; 3.16.0 also deduplicated and indexed it).
# Duplicates already stored are merged first: a duplicate permission's role links move to the
# oldest permission with the same three, then the duplicate permissions and links go, keeping the
# oldest row (lowest id).
class AddUniqueIndexesToPermissionLinks < ActiveRecord::Migration[8.1]
  UNIQUE = {
    permissions: [:predicate_id, :action_id, :target_id],
    permission_roles: [:role_id, :permission_id]
  }.freeze

  def up
    move_links_to_the_oldest_permission
    UNIQUE.each do |table, columns|
      delete_duplicates(table, columns)
      add_index table, columns, unique: true, if_not_exists: true
    end
  end

  def down
    UNIQUE.each { |table, columns| remove_index table, columns, if_exists: true }
  end

  private

  def move_links_to_the_oldest_permission
    execute <<~SQL.squish
      UPDATE permission_roles
      SET permission_id = kept.kept_id
      FROM (
        SELECT id, MIN(id) OVER (PARTITION BY predicate_id, action_id, target_id) AS kept_id
        FROM permissions
      ) kept
      WHERE permission_roles.permission_id = kept.id AND kept.id <> kept.kept_id
    SQL
  end

  def delete_duplicates(table, columns)
    same = columns.map { |column| "duplicate.#{column} = kept.#{column}" }.join(' AND ')
    execute "DELETE FROM #{table} duplicate USING #{table} kept WHERE #{same} AND duplicate.id > kept.id"
  end
end
