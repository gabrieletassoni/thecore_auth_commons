# Layering, tests, CI and security scanning

> Moved from `CLAUDE.md` on 2026-11-11; tests and CI rewritten for the ATOM CI line on 2026-12-06 (thecore_auth_commons#12). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## No upward references

This is the lowest Thecore layer: it must never reference gems above it (`model_driven_api`, `rails_admin` via `thecore_ui_rails_admin`). Until 3.5.15 `Api::LdapServer` called `::ModelDrivenApi.smart_merge` (a no-op merge with `{}`) and `RailsAdmin::LdapServer` called `rails_admin` unconditionally, so loading `LdapServer` crashed in any app without those gems. Now `json_attrs` is plain `json_attrs || {}`, and since 3.16.0 (#45) the RailsAdmin configuration lives in thecore_ui_rails_admin. Covered by `test/ldap_server_json_attrs_test.rb`. 3.5.16 also removed an empty scaffolded `Endpoints::LdapServer < NonCrudEndpoints` (NonCrudEndpoints is model_driven_api's): harmless with lazy autoloading, a `NameError` at boot with eager loading. `test/eager_load_test.rb` eager-loads the whole engine without model_driven_api to keep this class of bug out (the dummy app gained a Devise initializer so `User` can load).

## Test infrastructure

- **Dummy app on PostgreSQL** (thecore ADR 0012), never SQLite. `test/dummy/config/database.yml` uses the `postgresql` adapter (`PGHOST`/`PGPORT`/`PGUSER`/`PGPASSWORD`, defaulting to `db`/`5432`/`postgres`/`postgres`); the test database is `THECORE_AUTH_COMMONS_TEST_DB` (default `thecore_auth_commons_test`), so parallel runs (one per ticket or branch) use their own databases on the same server.
- **`DATABASE_URL` swap in `test/dummy/config/boot.rb`**: `DATABASE_URL` overrides `database.yml`, and the devcontainer points it at the host app's dev DB. `boot.rb` keeps its server/credentials but always rewrites the database name to this gem's own (`THECORE_AUTH_COMMONS_TEST_DB` in test), so every entry point (`bin/rails db:*`, the suite) is covered.
- **Schema from the migrations**: the dummy app has no `db/` of its own. `test/test_helper.rb` creates the database when missing and runs every migration the app sees (this engine's and those of thecore_settings and thecore_background_jobs) before the suite. It also unsets `REDIS_URL` (thecore_background_jobs' first-boot Redis import): no Redis on the ATOM CI line.
- **The Gemfile holds only `gemspec` and the dev/test gems** (`pg`, `minitest ~> 5.25`, `minitest-reporters`, and `sprockets-rails`, the host contract thecore_background_jobs' jobs monitor needs at boot). Every runtime dependency, Rails included (`>= 8.1, < 8.2`), is in the gemspec, so a missing one fails the suite. `Gemfile.lock` is never committed. Minitest only.
- `test/gemspec_test.rb` (Rails line, MIT licence and its file) is self-contained (`ruby -Itest test/gemspec_test.rb`) and also runs inside `rake test`.
- Run: `THECORE_AUTH_COMMONS_TEST_DB=thecore_auth_commons_test_<branch> bundle exec rake test` (or `bin/test <file>`); `JUNIT_REPORT_DIR=tmp/junit` also writes the JUnit XML (`test/support/junit_report.rb`). With `CI` set, `test/dummy` eager-loads.

New behaviour starts as `confirmed` entries in `docs/BEHAVIOUR_INVENTORY.md` (thecore ADR 0013), with tests whose names start with the entry id, in the same commit as the code. No code for a gem outside the gemspec's dependency closure (thecore ADR 0014): see the inventory's Optional integrations table.

## CI and release (`.github/workflows/gempush.yml`)

`.github/workflows/gempush.yml` is only a thin caller of the ATOM CI line, `gabrieletassoni/thecore/.github/workflows/atom-ci.yml@atom-ci/v3` (thecore ADR 0011; the line's README on that branch is the reference). At every push and pull request, nightly (05:00 Europe/Rome, `schedule:`) and at release, the line runs:

- **lint**: rubocop and rubocop-rails at the versions pinned in the line's `ci/versions.yml`, on `.rubocop.yml`, which inherits the line's `ci/rubocop.yml`. `.rubocop_todo.yml` freezes the offences of 2026-12-06: new code may not add any, and nobody mass-autocorrects.
- **test**: `rake test` on PostgreSQL (no Redis), with SimpleCov line + branch coverage; it fails below `.coverage-floor.yml`, which is raised by hand only (after each Behaviour inventory seam lands).
- **security**: brakeman (blocking) and bundler-audit (blocking at release and nightly). Accepted findings go in `config/brakeman.ignore` (each with a note) or `.bundler-audit.yml` (each with an expiry and a note); there are none today.
- **sbom**: the gem SBOM (CycloneDX JSON 1.7) and its `.sha256`.
- **licences**: the licence gate on the SBOM, **blocking** (`licence-gate: blocking` in the caller): this gem (MIT, `LICENSE`) and every runtime dependency must declare a licence the Licence policy allows (thecore ADR 0015); an accepted exception goes in `.licence-exceptions.yml`, with a note.

Release: bump `lib/thecore_auth_commons/version.rb` (and `CHANGELOG.md`) and push to `release/3`. The line's publish job runs only on `release/3`, only when every job above is green and only for a version with no tag yet: it verifies the SBOM, pushes the gem to RubyGems.org, tags it and creates the GitHub release with the SBOM, its `.sha256` and the JUnit report attached. Then, in each host app, `bundle update thecore_auth_commons --conservative` and commit `Gemfile.lock` together with the moved submodule pointer.

The nightly is watched by the Nightly watcher (thecore ADR 0018): a red nightly becomes a "Nightly red" issue here.

## Security scanning

Configured in the GitHub repository settings, not in files: **CodeQL** default setup (report-only, Security → Code scanning), **secret scanning with push protection** (a push containing a recognised secret is rejected: remove it from the commit and rotate it, never bypass), **Dependabot alerts** with no `dependabot.yml`. Blocking scans (brakeman, bundler-audit, licences) run in the ATOM CI line above. When a finding needs work, open a GitHub issue (see Agent skills in `CLAUDE.md`).
