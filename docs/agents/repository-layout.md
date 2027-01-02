# Repository layout

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (full annotated file tree). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

```
app/
  controllers/users/
    sessions_controller.rb          # Devise override: local → LDAP fallback login
    omniauth_callbacks_controller.rb# OAuth2 callback handler
  jobs/
    background_ldap_import_job.rb   # ActiveJob wrapper for ThecoreAuthCommons.import_ldap_users_task
  models/
    user.rb                         # Devise model with role/password/admin validations
    role.rb                         # Named role; has many users (through role_users) and permissions
    role_user.rb                    # Join: User ↔ Role
    permission.rb                   # Triplet: predicate + action + target (unique)
    permission_role.rb              # Join: Permission ↔ Role
    predicate.rb                    # Vocabulary: "can" / "cannot"
    action.rb                       # Vocabulary: manage / create / read / update / destroy
    target.rb                       # Vocabulary: "all" + one row per AR model (underscore)
    ldap_server.rb                  # LDAP server config; destroy turns its users into local users
    otp_challenge.rb                # Email OTP challenge: digest only, eligibility rule from the host, request limit (#13)
    concerns/api/ldap_server.rb     # model_driven_api JSON attrs for LdapServer
    concerns/endpoints/ldap_server.rb
  services/ldap/
    authenticator.rb                # Tries each LdapServer in priority order; calls align_user on success
config/initializers/
  abilities.rb                      # Abilities::ThecoreAuthCommons — hardcoded base rules
  final_abilities.rb                # FinalAbilities — empty module; engines' classes there are merged last (AUTH-029)
  concern_cancancan.rb              # ThecoreAuthCommonsCanCanCanConcern — Abilities::*, DB permissions, then FinalAbilities::* into Ability
  after_initialize.rb               # Includes ThecoreAuthCommonsCanCanCanConcern into Ability at boot
  omniauth.rb                       # Registers Entra ID (single tenant only) / Google providers when env vars present
lib/
  thecore_auth_commons.rb           # Module-level helpers: seed_first_admin, check_user, align_user, generate_secure_password, import_ldap_users_task, entra_id_vars?, shared_entra_tenant?, google_oauth2_vars?
  thecore_auth_commons/engine.rb    # Inserts the two middlewares below
  thecore_auth_commons/login_failure_counts.rb       # LoginFailureCounts: the throttle's count, in PostgreSQL (no model), memory as fallback
  thecore_auth_commons/login_failure_throttle.rb     # LoginFailureThrottle: per-IP failed-login limit, right after RemoteIp
  thecore_auth_commons/load_routes_before_warden.rb  # LoadRoutesBeforeWarden: lazy routes loaded before Warden::Manager (private ticket 6329)
  thecore/seed.rb
db/
  seeds.rb                          # Creates first admin; populates predicates/actions/targets
  migrate/
    20160209153816_create_permissions_chain.rb  # Creates predicates, actions, targets, permissions, permission_roles
    20250516074016_create_ldap_servers.rb
    20250516075204_add_auth_source_to_user.rb
    20251216110301_add_ldap_match_fields_to_ldap_server.rb
    20251216111217_add_code_to_ldap_server.rb
    20261125150000_remove_admin_password_index_from_ldap_servers.rb
    20261209120000_create_otp_challenges.rb
    20261209170000_add_superseded_at_to_otp_challenges.rb  # OTP request limit: superseded codes kept to be counted
    20261222120000_create_login_failure_counts.rb          # LoginFailureThrottle's shared count (no model)
```

Root files of the ATOM CI line (thecore ADR 0011, 0012): `.github/workflows/gempush.yml` (thin caller
of `atom-ci/v3`), `.rubocop.yml` + `.rubocop` + `.rubocop_todo.yml` (lint on the line's base, frozen
2026-12-06), `.coverage-floor.yml`, `Rakefile` (`rake test`), `Gemfile` (`gemspec` + dev/test gems),
`LICENSE` (MIT), `docs/BEHAVIOUR_INVENTORY.md`. Tests: `test/*_test.rb` against the Dummy app
`test/dummy` (PostgreSQL), `test/support/junit_report.rb`.
