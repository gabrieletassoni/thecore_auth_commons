# frozen_string_literal: true

# Rules the database role permissions may not override (thecore ADR 0014 kind B):
# ThecoreAuthCommonsCanCanCanConcern merges every class an engine defines here after the role
# permissions, in name order (AUTH-029).
module FinalAbilities
  # The Action vocabulary is never created nor destroyed through an Ability, whatever an admin flag
  # or a role grants (AUTH-040, #26): destroying one would destroy every permission using it.
  class ThecoreAuthCommons
    include CanCan::Ability

    def initialize(_user)
      cannot [:create, :destroy], ::Action
    end
  end
end
