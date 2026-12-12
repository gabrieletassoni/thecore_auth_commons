# frozen_string_literal: true

# One user per email in any letter case (AUTH-052, #33): before 3.16.0 an LDAP sign-in as
# `Luigi@Example.com` created a second user next to `luigi@example.com`. For each such group the
# oldest user (lowest id) stays; each copy gives it its admin flag and roles, and every row of any
# table whose foreign key references users moves to it, then the copy is deleted. A move that a
# unique index refuses is left as it is, and so is that copy (reported): the migration never fails
# on host data it doesn't know.
class MergeCaseDuplicateUsers < ActiveRecord::Migration[8.1]
  def up
    duplicate_groups.each do |ids|
      kept, *copies = ids
      copies.each { |copy| merge(copy, into: kept) }
    end
  end

  def down; end

  private

  def duplicate_groups
    select_rows(<<~SQL.squish).map { |(ids)| ids.delete('{}').split(',').map(&:to_i).sort }
      SELECT array_agg(id) FROM users GROUP BY lower(trim(email)) HAVING COUNT(*) > 1
    SQL
  end

  def merge(copy, into:)
    execute "UPDATE users SET admin = TRUE WHERE id = #{into} AND (SELECT admin FROM users WHERE id = #{copy})"
    execute "DELETE FROM role_users WHERE user_id = #{copy} " \
            "AND role_id IN (SELECT role_id FROM role_users WHERE user_id = #{into})"
    moved = user_references.map { |table, column| move(table, column, copy, into) }.all?
    if moved
      execute "DELETE FROM users WHERE id = #{copy}"
      say "user #{copy} merged into user #{into}"
    else
      say "user #{copy} NOT merged into user #{into}: a unique index refused moving its rows, merge it by hand"
    end
  end

  def move(table, column, copy, into)
    connection.transaction(requires_new: true) do
      execute "UPDATE #{quote_table_name(table)} SET #{quote_column_name(column)} = #{into} " \
              "WHERE #{quote_column_name(column)} = #{copy}"
    end
    true
  rescue ActiveRecord::RecordNotUnique
    false
  end

  # Every (table, column) whose foreign key references users.id, this gem's role_users included.
  def user_references
    @user_references ||= select_rows(<<~SQL.squish)
      SELECT rel.relname, att.attname
      FROM pg_constraint con
      JOIN pg_class rel ON rel.oid = con.conrelid
      JOIN pg_attribute att ON att.attrelid = con.conrelid AND att.attnum = ANY (con.conkey)
      WHERE con.contype = 'f' AND con.confrelid = 'users'::regclass
    SQL
  end
end
