# Behaviour inventory: thecore_auth_commons

- **ATOM**: thecore_auth_commons, release line 3 (3.11.0)
- **Last full audit**: none
- **Seams**: Authorization, abilities and DB permissions (not drafted) · Local and LDAP sign-in (not drafted) · OAuth sign-in (not drafted) · LDAP servers (not drafted) · LDAP user import (not drafted) · Failed-login limit (not drafted) · Routes before Warden (not drafted) · Seeds and first admin (not drafted)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `AUTH-`, to
confirm with the first draft). Inventory, tests and code change in the same commit.

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (thecore_auth_commons#12, 2026-12-06) per thecore ADR 0014.

| guard | seam | kind | action |
| --- | --- | --- | --- |
| `app/models/concerns/rails_admin/ldap_server.rb:7` `respond_to?(:rails_admin)` | LDAP servers | A | moves to thecore_ui_rails_admin (navigation label and icon, write-only `admin_password` as a `:password` field), in its Phase A (thecore_ui_rails_admin#23), released as a pair |
| `app/models/ldap_server.rb:38` `defined?(super)` in `ransackable_attributes` (Ransack, brought by model_driven_api) | LDAP servers | A (proposed) | the "`admin_password` is not ransackable" half belongs where Ransack is loaded: model_driven_api's Phase A (model_driven_api#9) decides between moving it there and a kind B hook; until then the guard stays (security behaviour, not deleted) |
| `config/initializers/after_initialize.rb:7` `Ability` (unguarded: the host must define it) | Authorization | C | host contract: the host's `Ability` class, into which `ThecoreAuthCommonsCanCanCanConcern` is included; the Dummy app's `test/dummy/app/models/ability.rb` |
| `config/initializers/concern_cancancan.rb:18` `permission.target.name.classify.constantize rescue permission.target.name.to_sym` | Authorization | C | host contract: `Target` rows name the host's models (seeded from `ApplicationRecord.subclasses`), else the rule applies to the symbol; present and absent cases to test from the Authorization seam |
| `lib/thecore_auth_commons.rb:44-45, 140-143` `respond_to?(:name=)`, `:surname=`, `:name`, `:surname`, `:phone`, `:code` on `User` | OAuth sign-in, LDAP user import | C | host contract: the host's migrations add `users.name`, `surname`, `phone`, `code` (MyTask: the mytask ATOM); this gem's migrations don't |
| `sprockets-rails` only in the Gemfile | (thecore_background_jobs' jobs monitor) | C | host contract: the host's asset pipeline, which Mission Control - Jobs configures when the Dummy app boots |

Rails framework probes are not integrations (ADR 0014): `LoadRoutesBeforeWarden`'s
`respond_to?(:reload_routes_unless_loaded)` (Rails 7.2 had no lazy routes) was a dead branch once
the gemspec required Rails 8.1, and was deleted at the adoption. Guards inside the dependency
closure stay as they are: `config/initializers/omniauth.rb:1` `defined?(Devise::OmniAuth::UrlHelpers)`
(devise and omniauth are both runtime dependencies) and `lib/thecore_auth_commons.rb:156`
`respond_to?(:admin)` (this gem's own column). No dead branch (kind D) was found.
