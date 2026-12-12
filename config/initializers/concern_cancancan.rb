module ThecoreAuthCommonsCanCanCanConcern
  extend ActiveSupport::Concern

  included do
    # The layers, CanCan "last wins": the base rules, every other Abilities::*, the user's role
    # permissions from the database, then the FinalAbilities::* no role permission may lift.
    def initialize(user)
      merge Abilities::ThecoreAuthCommons.new user
      merge_abilities(Abilities.constants(false) - [:ThecoreAuthCommons], Abilities, user)
      apply_role_permissions(user) if user.present?
      merge_abilities(FinalAbilities.constants(false).sort, FinalAbilities, user)
    end

    private

    def merge_abilities(names, namespace, user)
      names.each do |name|
        const = namespace.const_get(name)
        merge const.new(user) if const.is_a? Class
      end
    end

    # E.g. can :manage, :all
    def apply_role_permissions(user)
      ::Permission.joins(roles: :users).where(users: { id: user.id }).order(:id).each do |permission|
        target = permission.target.name.classify.constantize rescue permission.target.name.to_sym
        send(permission.predicate.name.to_sym, permission.action.name.to_sym, target)
      end
    end
  end
end
