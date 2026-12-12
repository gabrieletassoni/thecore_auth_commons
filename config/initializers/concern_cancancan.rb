module ThecoreAuthCommonsCanCanCanConcern
  extend ActiveSupport::Concern

  included do
    # The layers, CanCan "last wins": the base rules, every other Abilities::*, the user's role
    # permissions from the database, then the FinalAbilities::* no role permission may lift.
    # Abilities::* keep their definition order (unchanged); FinalAbilities::* go in name order, so
    # their precedence never depends on which gem loads first. The helpers are prefixed: they live
    # in the host's Ability. initialize is defined in the class itself (included block), so it
    # replaces the host's own empty one.
    def initialize(user)
      merge Abilities::ThecoreAuthCommons.new user
      thecore_merge_abilities(Abilities.constants(false) - [:ThecoreAuthCommons], Abilities, user)
      thecore_apply_role_permissions(user) if user.present?
      thecore_merge_abilities(FinalAbilities.constants(false).sort, FinalAbilities, user)
    end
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
      predicate = permission.predicate.name
      # Only can / cannot: any other name stored before Predicate validated it is skipped, never
      # called on the Ability, so one bad row doesn't break every request of its role (AUTH-035).
      unless ::Predicate::NAMES.include?(predicate)
        Rails.logger.warn(%(Permission #{permission.id} skipped: predicate "#{predicate}" is not can or cannot ) +
                          %((action "#{permission.action.name}", target "#{permission.target.name}")))
        next
      end
      send(predicate.to_sym, permission.action.name.to_sym, thecore_permission_subject(permission.target.name))
    end
  end

  # A Target names a model (user, users, User, thecore_settings/setting), else it is a Symbol
  # (all, dashboard): never another Ruby constant, so `file` is :file, not File (AUTH-034).
  def thecore_permission_subject(name)
    constant = name.classify.safe_constantize
    constant.is_a?(Class) && constant < ActiveRecord::Base ? constant : name.to_sym
  end
end
