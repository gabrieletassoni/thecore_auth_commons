class RoleUser < ApplicationRecord
  belongs_to :user, inverse_of: :role_users
  belongs_to :role, inverse_of: :role_users

  # A role may be linked to a user more than once: hosts tell the links apart with their own columns
  # (MyTask's task_type_id) (AUTH-039).
end
