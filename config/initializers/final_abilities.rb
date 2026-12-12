# frozen_string_literal: true

# Rules the database role permissions may not override (thecore ADR 0014 kind B, empty by default):
# ThecoreAuthCommonsCanCanCanConcern merges every class an engine defines here after the role
# permissions, in name order (AUTH-029).
module FinalAbilities
end
