module ThecoreAuthCommonsCanCanCanConcern
  extend ActiveSupport::Concern

  included do
    # The layers, CanCan "last wins": the base rules, every other Abilities::*, the user's role
    # permissions from the database, then the FinalAbilities::* no role permission may lift.
    # Abilities::* keep their definition order (unchanged); FinalAbilities::* go in name order, so
    # their precedence never depends on which gem loads first. The helpers are prefixed: they live
    # in the host's Ability.
    def initialize(user)
      merge Abilities::ThecoreAuthCommons.new user
      thecore_merge_abilities(Abilities.constants(false) - [:ThecoreAuthCommons], Abilities, user)
      thecore_apply_role_permissions(user) if user.present?
      thecore_merge_abilities(FinalAbilities.constants(false).sort, FinalAbilities, user)
    end

    private

    def thecore_merge_abilities(names, namespace, user)
      names.each do |name|
        const = namespace.const_get(name)
        merge const.new(user) if const.is_a? Class
      end
    end

    # E.g. can :manage, :all
    def thecore_apply_role_permissions(user)
      ::Permission.joins(roles: :users).where(users: { id: user.id }).order(:id).each do |permission|
        send(permission.predicate.name.to_sym, permission.action.name.to_sym, thecore_permission_subject(permission.target.name))
      end
    end

    # A Target names a model (user, users, User, thecore_settings/setting), else it is a Symbol
    # (all, dashboard): never another Ruby constant, so `file` is :file, not File (AUTH-034).
    def thecore_permission_subject(name)
      constant = name.classify.safe_constantize
      constant.is_a?(Class) && constant < ActiveRecord::Base ? constant : name.to_sym
    end
  end
end
