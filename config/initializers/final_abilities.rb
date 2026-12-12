# frozen_string_literal: true

# Rules the database role permissions may not override (thecore ADR 0014 kind B):
# ThecoreAuthCommonsCanCanCanConcern merges every class an engine defines here after the role
# permissions, in name order (AUTH-029).
module FinalAbilities
  # The Action vocabulary is never created nor destroyed through an Ability, whatever an admin flag
  # or a role grants (AUTH-040, #26): destroying one would destroy every permission using it. Log
  # tables are for admins only (AUTH-097).
  class ThecoreAuthCommons
    include CanCan::Ability

    def initialize(user)
      cannot [:create, :destroy], ::Action
      # Log tables (a model class name ending in Log) are for admins only, in RailsAdmin and
      # through the API, whatever a role grants (AUTH-097, #56).
      log_models.each { |model| cannot :manage, model } unless user&.admin?
    end

    private

    def log_models
      ActiveRecord::Base.descendants.select { |model| model.name.to_s.end_with?('Log') && !model.abstract_class? }
    end
  end
end
