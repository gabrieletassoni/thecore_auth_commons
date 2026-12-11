# Behaviour inventory: thecore_auth_commons

- **ATOM**: thecore_auth_commons, release line 3 (3.12.0)
- **Last full audit**: none
- **Seams**: Authorization, abilities and DB permissions (not drafted) · Local and LDAP sign-in (not drafted) · OAuth sign-in (not drafted) · LDAP servers (not drafted) · LDAP user import (not drafted) · Failed-login limit (not drafted) · Routes before Warden (not drafted) · Seeds and first admin (not drafted) · Email OTP challenge (confirmed, #13) · User roles (`has_role?` only, #14)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `AUTH-`, to
confirm with the first draft). Inventory, tests and code change in the same commit.

## Email OTP challenge

`OtpChallenge.issue` / `OtpChallenge.verify` (`app/models/otp_challenge.rb`), with the eligibility
rule `ThecoreAuthCommons.otp_eligibility` the host sets. New behaviour, confirmed from the agreed
acceptance criteria of #13 (ADR 0013): a passwordless access code emailed to a subject. The gem
neither sends the email nor opens a session: the host does both (a session through
model_driven_api's subject sessions, which sits above this gem).

| id | given / when / then | risk | status | test |
| --- | --- | --- | --- | --- |
| AUTH-001 | given an eligibility rule that returns a subject for the email and the request context, when `issue(email:, **context)`, then a challenge for that subject comes back with a 6-digit code readable only in memory (`otp`); the row stores only its bcrypt digest and expires 5 minutes later | security | confirmed | `test/otp_challenge_test.rb` |
| AUTH-002 | given the rule returns nil, or no rule is set, when `issue`, then nil and no row: the caller answers one generic refusal (`invalid_credentials`) | security | confirmed | `test/otp_challenge_test.rb` |
| AUTH-003 | given a pending or spent challenge for an email, when `issue` runs again for the same email in any letter case, then the older challenges are superseded (kept only to be counted) and only the new code verifies | security | confirmed | `test/otp_challenge_test.rb` |
| AUTH-004 | given a pending challenge, when `verify(email:, otp:)` with the right code (email in any case, surrounding blanks ignored), then `[:ok, subject]`; the same code again answers `[:otp_invalid, nil]` (single use) | security | confirmed | `test/otp_challenge_test.rb` |
| AUTH-005 | given a pending challenge, when `verify` with a wrong code, then `[:otp_invalid, nil]`, and the 3rd wrong code `[:otp_attempts_exceeded, nil]`; after that even the right code answers `[:otp_attempts_exceeded, nil]` | security | confirmed | `test/otp_challenge_test.rb` |
| AUTH-006 | given a challenge issued more than 5 minutes ago, when `verify` with the right code, then `[:otp_expired, nil]` | security | confirmed | `test/otp_challenge_test.rb` |
| AUTH-007 | given no challenge for an email, when `verify`, then `[:otp_invalid, nil]` | security | confirmed | `test/otp_challenge_test.rb` |
| AUTH-008 | given one pending challenge, when two requests verify the right code at the same time, then exactly one gets `:ok` (row lock on verification) | security | confirmed | `test/otp_challenge_concurrency_test.rb` |
| AUTH-009 | given an email already issued `ThecoreAuthCommons.otp_request_limit` codes (default 3) within `otp_request_window` (default 30 minutes), when `issue` for an eligible request, then `OtpChallenge::RequestsExceeded` with `retry_at` (when the oldest counted code leaves the window) and `retry_after` (whole seconds, at least 1) and no new code; requests the eligibility rule refuses count nothing; a nil or 0 limit turns it off; simultaneous requests of one email never overrun it (advisory lock) | security | confirmed | `test/otp_challenge_request_limit_test.rb`, `test/otp_challenge_concurrency_test.rb` |
| AUTH-010 | given a code the host could not deliver, when `challenge.discard`, then the code cannot be verified and does not count toward the request limit | security | confirmed | `test/otp_challenge_request_limit_test.rb` |

## User roles

`User#has_role?` (`app/models/user.rb`). Bug fix #14: it compared `Role` records with a String, so
it answered false for every role; hosts had to query the roles directly.

| id | given / when / then | risk | status | test |
| --- | --- | --- | --- | --- |
| AUTH-011 | given a user linked to a Role named `supervisor`, when `has_role?("supervisor")` or `has_role?(:supervisor)`, then true; for a role name the user is not linked to (existing or not), or for a user without roles, then false; the name matches in any letter case (Role names are unique in any case), otherwise exactly (`super`, `supervisor ` answer false) | correctness | confirmed | `test/user_has_role_test.rb` |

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
