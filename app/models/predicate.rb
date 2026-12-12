class Predicate < ApplicationRecord
    # The method each permission calls on the Ability (AUTH-035).
    NAMES = %w[can cannot].freeze

    has_many :permissions, dependent: :destroy, inverse_of: :predicate

    validates :name, inclusion: { in: NAMES }
end
