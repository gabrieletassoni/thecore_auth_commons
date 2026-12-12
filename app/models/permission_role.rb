class PermissionRole < ApplicationRecord
  belongs_to :role, inverse_of: :permission_roles
  belongs_to :permission, inverse_of: :permission_roles

  # One link per role and permission, also unique in the database (AUTH-039).
  validates :permission_id, uniqueness: { scope: :role_id }
end
