# CLAUDE.md — thecore_auth_commons

## Purpose

Rails engine that provides authentication (Devise: local, LDAP, OAuth2) and database-driven role-based authorization (CanCanCan) for the Thecore ecosystem. Lowest Thecore layer; public gem on RubyGems.

## Where things are

- `app/models/` — `User`, `Role`, `RoleUser`, `Permission` (predicate + action + target), `PermissionRole`, vocabularies `Predicate`/`Action`/`Target`, `LdapServer` (+ its `api`/`rails_admin` concerns), `OtpChallenge` (email OTP)
- `app/controllers/users/` — `SessionsController` (local → LDAP fallback), `OmniauthCallbacksController`
- `app/services/ldap/authenticator.rb`, `app/jobs/background_ldap_import_job.rb`
- `config/initializers/` — `abilities.rb` (base rules), `concern_cancancan.rb` + `after_initialize.rb` (DB permissions into the host's `Ability`, in `to_prepare`: again after every dev reload), `omniauth.rb`
- `lib/thecore_auth_commons.rb` — `seed_first_admin`, `check_user`, `align_user`, `generate_secure_password`, `import_ldap_users_task`
- `db/seeds.rb`, `db/migrate/`; full annotated tree in `docs/agents/repository-layout.md`

## Read before working on…

| Topic | File |
| --- | --- |
| Full file tree | `docs/agents/repository-layout.md` |
| Behaviour inventory, Optional integrations (ADR 0013/0014) | `docs/BEHAVIOUR_INVENTORY.md` |
| Ability layers, permission order, multiple roles, `can`/`cannot` | `docs/agents/authorization.md` |
| Login flow, LDAP group → role, OAuth2 `check_user`, seeds/first admin, LdapServer removal, Devise 5, routes before Warden, failed-login limit, write-only `admin_password` | `docs/agents/authentication.md` |
| No upward references, Postgres test setup, ATOM CI line and release, security scanning | `docs/agents/testing-ci-and-security.md` |
| Tickets (GitHub Issues), triage labels, glossary/ADR layout | `docs/agents/issue-tracker.md`, `triage-labels.md`, `domain.md` |

## Key conventions

- **can + can is always additive**: only an explicit `cannot` revokes a grant; DB permissions apply in `permission.id` order, never role-assignment order (`docs/agents/authorization.md`). The host app's `Ability` class must exist; this engine does not define it. Rules no role permission may lift go in a `FinalAbilities::*` class (merged last, AUTH-029); rules a role may override stay in `Abilities::*`.
- **Adding a new permission at runtime**: create `Permission` (predicate + action + target), create `PermissionRole` linking it to a `Role`, assign the `Role` to the `User`. Takes effect on next request (Ability is instantiated per-request).
- **Never create or delete Action records**: `FinalAbilities::ThecoreAuthCommons` refuses `create` and `destroy` on `Action` to every Ability, admins and `manage all` roles included (AUTH-040): destroying one destroys every permission using it.
- **Log tables are for admins only** (AUTH-097): `FinalAbilities::ThecoreAuthCommons` refuses every model whose class name ends in `Log` to non-admins, in RailsAdmin and the API; a new log model gets this by its name.
- **`align_user` saves with `validate: false`**: intentional — LDAP-sourced users may lack fields required by the host app's validations (e.g. `name`, `surname`). Do not change this without checking host-app model constraints.
- **`generate_secure_password`**: always produces a password compliant with the policy (upper + lower + digit + special). Used for LDAP/OAuth users and the seeded admin; minimum length 4, default 20; draws from `SecureRandom` (since 3.6.2; before, Ruby's default PRNG).
- **OAuth `check_user`** takes the email only from the provider-verified `omniauth.auth`, never from request params; never grants admin, never rewrites an existing user's password. Only a POST (with the CSRF token) starts OAuth: never add `:get` to `allowed_request_methods` (`docs/agents/authentication.md`).
- **Locked users**: `User#active_for_authentication?` (`super && !locked?`) is the one check every login channel and every request uses, here and in the gems above; the sign-in form answers exactly like a wrong password (401), elsewhere `devise.failure.user_locked` with the same words; never Devise's `:locked` key (`docs/agents/authentication.md`).
- **First admin** is seeded only when no admin exists (keep this guard: existing installations must not change) and never takes over a non-admin user holding its email; its generated password is never logged. Seeds must run after all models are loaded (`Target` rows come from `ApplicationRecord.subclasses`).
- **`Thecore::Seed.save_setting`** fills a missing or blank key, never a value; booleans as `"true"`/`"false"`; its log never shows the value (`docs/agents/authentication.md`, Seeds).
- **Email OTP challenge** (`OtpChallenge`, #13): digest only, 6 digits, 5 minutes, 3 wrong attempts, single use, a new code supersedes older ones (only the latest verifies), row lock on verify, at most `otp_request_limit` codes per email per `otp_request_window` (3 / 30 minutes; `RequestsExceeded`, advisory lock per email), `discard` for an undelivered code; who may receive a code is the host's `ThecoreAuthCommons.otp_eligibility` (nil = nobody). It never sends the email nor opens a session: the host does, e.g. through model_driven_api's subject sessions (`docs/agents/authentication.md`).
- **Failed-login limit** (`LoginFailureThrottle`, 3.8.0): only failures count, Registered devices' 401s included when `THECORE_DEVICE_LOGIN=enabled` (AUTH-101), X-Forwarded-For only from trusted proxies, `THECORE_LOGIN_FAILURES_PER_MINUTE` (20, 0 = off), counted in PostgreSQL by every Puma worker together (`LoginFailureCounts`, table `login_failure_counts`, no model on purpose; process memory only while the table can't be used; no Redis: thecore ADR 0017), NullStore in tests (`docs/agents/authentication.md`).
- **Routes load before Warden** (`LoadRoutesBeforeWarden`, 3.8.2): with lazy routes (Rails 8, eager_load off) the first request's Warden had no Devise strategy, so the first sign-in of a process was refused; keep it right before `Warden::Manager` (`docs/agents/authentication.md`).
- **`LdapServer#admin_password` is write-only and encrypted** (AUTH-079): never serialized, not ransackable, RailsAdmin `:password` field, filtered in `inspect`, encrypted at rest with a key derived from `SECRET_KEY_BASE` unless the host has Active Record encryption keys; never add a path that returns it (`docs/agents/authentication.md`).
- **LDAP transport** (AUTH-078): every LDAP connection goes through `LdapServer#ldap` (`transport`: plain / ldaps_unverified / ldaps_customer_ca / ldaps_system_ca); never build `Net::LDAP.new` elsewhere.
- **LdapServer destroy keeps its users** (turns them into local users); never destroy them (`docs/agents/authentication.md`).
- **`BackgroundLdapImportJob` queue**: `queue_as { ThecoreBackgroundJobs.queue_name(:default) }` (block form, `<COMPOSE_PROJECT_NAME>_default`, `notset_default` when unset: the only queue the Solid Queue worker polls, thecore ADR 0017). `thecore_background_jobs` is a runtime dependency (3.10.0; no cycle: it depends only on solid_queue, mission_control-jobs, thecore_settings, redis-client, cancancan), so the dummy app loads its engine too: hence `sprockets-rails` (Gemfile, a host contract) and `test/dummy/app/assets/config/manifest.js`.
- **No upward references**: this is the lowest Thecore layer: it must never reference gems above it (`model_driven_api`, `rails_admin` via `thecore_ui_rails_admin`); `test/eager_load_test.rb` guards it.
- **Postgres only**, never SQLite, never Redis. `test/dummy/config/boot.rb` rewrites `DATABASE_URL`'s database name (`THECORE_AUTH_COMMONS_TEST_DB` in test) so tests never touch the host's dev DB.
- **Behaviour inventory** (`docs/BEHAVIOUR_INVENTORY.md`, thecore ADR 0013): new behaviour starts as `confirmed` entries, tests named after the entry id. No code for a gem outside the gemspec's dependency closure (ADR 0014): see its Optional integrations table.
- **CI = the ATOM CI line**: `.github/workflows/gempush.yml` is only a thin caller of `gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3` (lint on the frozen `.rubocop_todo.yml`, tests with the `.coverage-floor.yml` floor, brakeman + bundler-audit, SBOM, blocking licence gate; publish to RubyGems only on `release/3`, all green, new version). Gemfile = `gemspec` + dev/test gems, `rails >= 8.1, < 8.2` in the gemspec, no `Gemfile.lock` committed (`docs/agents/testing-ci-and-security.md`).
- **Secret push protection**: if it fires on a real secret, remove it from the commit and rotate the secret; never bypass it.

## Commands

- Suite: `THECORE_AUTH_COMMONS_TEST_DB=thecore_auth_commons_test_<branch> bundle exec rake test` (the helper creates and migrates the database; `bin/test <file>` for one file); `JUNIT_REPORT_DIR=tmp/junit` also writes the JUnit XML, as CI does.
- Lint: rubocop 1.93.0 + rubocop-rails 2.38.0 (the line's pins), `rubocop` from the gem root.
- Seeds: `rails db:seed` (or `rails thecore_auth_commons:db:seed` in host context).

## Development workflow

- **Update this CLAUDE.md, or the `docs/agents/` file it points to,** when adding models, changing the auth flow, adding OAuth providers, or modifying permission resolution logic.
- **Update README.md** when environment variables, setup steps, or user-facing behaviour change.
- **Update the user guide** [`docs/AUTHENTICATION.md` on gabrieletassoni/thecore](https://github.com/gabrieletassoni/thecore/blob/master/docs/AUTHENTICATION.md) in the same piece of work whenever a sign-in method, an environment variable, or any behaviour it describes is added, changed or removed (push to thecore `master`, `docs: …`): every variable with its default, effect and when it is read; rewrite its **Changing** notes when their ticket lands.
- The engine has no host-specific logic. Keep it generic; host-app customization belongs in `config/initializers/` of the host app.

## Agent skills

### Issue tracker

Tasks, issues, bugs, tickets and specs for this repository live **only** in its GitHub Issues
(`gabrieletassoni/thecore_auth_commons`), handled with the `gh` CLI. See `docs/agents/issue-tracker.md`.

**Mandatory rule.** Whenever a skill or development work creates, reads, updates, comments on,
assigns, blocks or closes a task, issue, bug, ticket or spec (for example /to-tickets, /to-spec,
/triage, /wayfinder, /implement, /diagnosing-bugs, /code-review, closing a piece of work, a bug found
during a session), do it in this repository's GitHub Issues following `docs/agents/issue-tracker.md`.
Never use private tracker, `.scratch/` or local Markdown files as a tracker: private tracker is only for the repositories
on Bancolini's GitLab. `#123` means a GitHub issue number of this repository. If `gh` doesn't work,
stop and say so instead of falling back to another tracker.

### Triage labels

The five canonical triage roles map to GitHub labels with the same name (`needs-triage`,
`needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root, created lazily when the first
term or decision is resolved. See `docs/agents/domain.md`.

### Skills

Matt Pocock's skills come from the `mattpocock-skills` Claude Code plugin installed on the
developer's **host** (`claude plugins install mattpocock-skills`, official marketplace), never
vendored here: no `.agents/skills/`, `.claude/commands/` or `skills-lock.json`. Its `ask-matt` skill
maps how the skills connect.
