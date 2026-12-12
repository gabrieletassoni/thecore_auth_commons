class RoleUser < ApplicationRecord
  belongs_to :user, inverse_of: :role_users
  belongs_to :role, inverse_of: :role_users

  # One link per role and user, also unique in the database (AUTH-039).
  validates :role_id, uniqueness: { scope: :user_id }
end
