class Action < ApplicationRecord
    has_many :permissions, dependent: :destroy, inverse_of: :action

    # CanCanCan's actions are lowercase symbols: `Read` would grant only :Read (AUTH-035).
    validates :name, presence: true, format: { without: /[A-Z]/ }
end
