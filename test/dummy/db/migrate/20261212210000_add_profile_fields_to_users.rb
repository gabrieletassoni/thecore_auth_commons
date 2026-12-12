# frozen_string_literal: true

# Dummy app only (thecore ADR 0014 kind C): the profile columns a host adds to users (MyTask: the
# mytask ATOM), which align_user and check_user fill when present (AUTH-053, AUTH-066).
class AddProfileFieldsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :name, :string, if_not_exists: true
    add_column :users, :surname, :string, if_not_exists: true
    add_column :users, :phone, :string, if_not_exists: true
    add_column :users, :code, :string, if_not_exists: true
  end
end
