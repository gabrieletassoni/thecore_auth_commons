module Abilities
    class ThecoreAuthCommons
        include CanCan::Ability
        def initialize user
            # Main abilities file for Thecore applications
            if user.present?
                # Users' abilities
                self_edit user
                if user.admin?
                    # Admins' abiities
                    can :manage, :all # only allow admin users to access Rails Admin
                    cannot :create, ::Action
                    # prevents killing himself
                    cannot :destroy, ::User do |u| 
                        u.id == user.id
                    end
                end
            end
        end

      private

        # The registered self-editable attributes of the user's own record (AUTH-098, #57).
        def self_edit user
            attributes = ::ThecoreAuthCommons.self_editable_user_attributes.map(&:to_sym)
            can :update, ::User, attributes, id: user.id if attributes.any?
        end
    end
end
