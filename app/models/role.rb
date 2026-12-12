class Role < ApplicationRecord
    # VALIDATIONS
    validates :name, presence: true, uniqueness: { case_sensitive: false }
    # REFERENCES
    has_many :role_users, dependent: :destroy, inverse_of: :role
    has_many :users, through: :role_users, inverse_of: :roles
    has_many :permission_roles, dependent: :destroy, inverse_of: :role
    has_many :permissions, through: :permission_roles, inverse_of: :roles
    
    # roles.<name>, else the legacy top-level key when it is a String (deprecated: a name like
    # `admin` is a whole translation namespace there), else the titleized name (AUTH-042).
    def display_name
        key = name.to_s.parameterize.underscore
        return name.to_s.titleize if key.blank?

        legacy = I18n.t(key, default: nil)
        I18n.t("roles.#{key}", default: legacy.is_a?(String) ? legacy : name.to_s.titleize)
    end
end
