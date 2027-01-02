# Changelog

## [Unreleased]

## [3.23.0] - 2027-01-02

Security hardening of the failed-login limit. **Hosts: update.** No migration, no new setting.

### Fixed
- The failed-login limit recognises a login's path as Rails' router does (AUTH-091), on every path it watches.
- The web login answers `401` with the sign-in form to every refusal, whatever format was asked (AUTH-047), so every refusal counts. A browser sees no difference; a client asking another format got an error page with another status.

### Added
- The failed-login limit covers model_driven_api's Registered devices (#64, AUTH-101, AUTH-102): with `THECORE_DEVICE_LOGIN=enabled`, a `401` of `POST /api/vN/auth/device/registration`, `challenge` or `session` counts with the other failed logins of the same IP, and over `THECORE_LOGIN_FAILURES_PER_MINUTE` the three answer `429`. Successes never count, nor do the refusals that are no guess at a code or a key (`403`, `422`, `400`). Without device login nothing changes.

## [3.22.0] - 2027-01-02

### Changed
- Entra ID sign-in needs a single tenant, as for model_driven_api's API subjects (AUTH-100): with `ENTRA_TENANT_ID` set to `common`, `organizations`, `consumers` or the id of `consumers` (blanks and letter case ignored) the `microsoft` provider is not registered, no button, route or login method offers it, and a warning at boot says why. **Hosts: set `ENTRA_TENANT_ID` to your own directory (tenant) id.** A single tenant, Google, local and LDAP sign-in are unchanged. The list is `ThecoreAuthCommons::SHARED_ENTRA_TENANTS`.

## [3.21.0] - 2026-12-30

### Changed
- The Entra ID sign-in always asks which account to use (`prompt=select_account`, AUTH-062), as Google's already did: on a shared PC nobody enters with the account a colleague left signed in. It holds for the Users' sign-in and for model_driven_api's non-User subjects.

## [3.20.0] - 2026-12-30

### Added
- `ThecoreAuthCommons.oauth_providers` (AUTH-099): the OmniAuth settings of each configured provider, in one place. The Users' sign-in registers its providers from it, unchanged; model_driven_api reads it for the OAuth sign-in of non-User subjects.

## [3.19.0] - 2026-12-22

### Fixed
- **The failed-login limit holds per installation, whatever the number of Puma workers** (#58, AUTH-090): the count moves from each process's memory to the app's own PostgreSQL (table `login_failure_counts`, migration `CreateLoginFailureCounts`: run `thecore:db:update`). Until now N workers allowed up to N times `THECORE_LOGIN_FAILURES_PER_MINUTE` (measured with 5 workers and a limit of 20: 100 failed logins got through, now 20; attempts already in flight when the limit is reached may still get through, as before). A restart no longer resets the current minute. While the table can't be used (database down, migration not run yet) each process counts in memory, as before, and logs one warning a minute. Same variable, default, watched paths and `429` answer; no Redis, no new gem.

## [3.18.0] - 2026-12-15

### Added
- **Self-editable User attributes** (#57, AUTH-098): `ThecoreAuthCommons.allow_self_edit(:plant_id)` lets every signed-in user update those attributes of their own User record (`can :update, User, attrs, id: user.id`); privilege, identity and secret columns can't be registered. Nothing registered (the default): abilities as before. The JSON API enforces the list per attribute from model_driven_api 3.26.0 (MDA-141): hosts take both.

## [3.17.0] - 2026-12-12

### Changed
- **Log tables are for admins only** (#56, AUTH-097): every model whose class name ends in `Log` (ImportLog, IntegrationLog, SystemLog, …) can be read or managed only by admins, in RailsAdmin and through the API, whatever a role grants (`FinalAbilities::ThecoreAuthCommons`). No frontend reads them through the API (checked 2026-12-12).

## [3.16.2] - 2026-12-12

### Fixed
- **The LDAP admin password stays readable in production** (AUTH-079): 3.16.1 derived its key through `Rails.application.key_generator`, which did not give the same key in the migration that encrypted the stored password and in the running server (Labs, myapp3dev-acme: "can't be read"). The key is now derived explicitly from `SECRET_KEY_BASE` (PBKDF2-SHA256, 1000 iterations): exactly the key that migration used, so passwords it encrypted become readable again without any repair. **Hosts: take 3.16.2.**

## [3.16.1] - 2026-12-12

### Fixed
- **`role_users` is no longer unique** (AUTH-039): 3.16.0 added a unique index on `(role_id, user_id)`, and its migration deleted repeated user links, which hosts use on purpose (MyApp's `task_type_id`: one link per task type). The 3.16.0 migration no longer touches `role_users`, `DropUniqueIndexOnRoleUsers` drops the index where 3.16.0 created it, and `MergeCaseDuplicateUsers` moves a copy's user links instead of deleting the ones the oldest user already had. `permissions` and `permission_roles` stay unique. **Hosts: take 3.16.1, never 3.16.0.**

## [3.16.0] - 2026-12-12

Phase B of the ATOM test standard (thecore#43): the full behaviour inventory confirmed seam by seam with the maintainer and every disputed entry fixed. **Upgrade thecore_ui_rails_admin to 3.12.0 together** (LdapServer's RailsAdmin configuration moved there). Six migrations: run `thecore:db:update`.

### Changed
- **The LDAP import can be scheduled**: the seeds create the blank (off) Setting `schedules.cron_for_background_ldap_import_job`; a cron expression there schedules `BackgroundLdapImportJob` (#48, AUTH-081; the "run now" RailsAdmin action is thecore_ui_rails_admin#42).
- **The LDAP import locks users who left the directory or are disabled in AD** (#50, AUTH-084), only after a complete search, never the last unlocked admin, marking `users.locked_by_ldap` (migration `AddLockedByLdapToUsers`); it unlocks them when they come back enabled; locks set by hand stay.
- **LDAP transport per server** (#43, AUTH-078): `ldap_servers.transport` = `plain`, `ldaps_unverified`, `ldaps_customer_ca` (with `ca_certificate`, PEM) or `ldaps_system_ca`; the last two verify the certificate chain and the host name. Existing servers keep their behaviour (`use_ssl` true → `ldaps_unverified`); `use_ssl` stays, mirroring the transport, and a client setting only it keeps the old meaning. Every LDAP caller connects through `LdapServer#ldap`. Migration `AddTransportToLdapServers`.
- **OAuth users are matched by the provider's id** (#40, AUTH-070): the first Google / Entra ID sign-in of a user stores `users.oauth_provider` + `oauth_uid` (migration `AddOauthIdentityToUsers`), later sign-ins find the user by them; another id with a linked email is refused. `check_user` takes `uid:` (without it, email only: model_driven_api#13).
- **OAuth creates users only for `OAUTH_ALLOWED_DOMAINS`** (#39, AUTH-071): comma-separated email domains; unset (the default) nobody is created through Google or Entra ID, existing users still sign in. Set it before relying on OAuth self-registration (no Labs backend has OAuth configured, 2026-12-12).
- **LDAP groups now drive roles and admin both ways** (#34, AUTH-054, AUTH-095, AUTH-096): a role link LDAP makes is marked with its server (`role_users.ldap_server_id`) and removed when the user leaves the group; admin given by an admin group (`users.admin_granted_by_ldap`) is taken back outside them, never from the last admin. Links and admin flags that existed before, or set by hand, are never touched. Migration `AddLdapMarkers`.

### Removed
- `RailsAdmin::LdapServer` (navigation label, icon, `admin_password` as a password field): thecore_ui_rails_admin configures LdapServer from its 3.12.0 (#45, thecore_ui_rails_admin#41; thecore ADR 0014 kind A). Update both together.

### Fixed
- The failed-login limit also watches model_driven_api's OAuth callbacks and every path under `RAILS_RELATIVE_URL_ROOT`, and answers 429 in the request's language (en, it) (#53, AUTH-091, AUTH-092).
- An LDAP import search that ends incomplete (size limit, any non-success result) is a failure for that server instead of a silent partial success (#51, AUTH-086; net-ldap already pages when the server supports it).
- The LDAP import (`rails ldap:sync_users`, `BackgroundLdapImportJob`, now `Ldap::Importer`) goes on past a failing server and fails only when every server failed (`ThecoreAuthCommons::LdapImportFailed`); its output gives counts per server and no email (#49, AUTH-083, AUTH-085).
- **Security**: `LdapServer#admin_password` is encrypted at rest (#46, AUTH-079), with the host's Active Record encryption keys or, when it has none (every Labs host), a key derived from `SECRET_KEY_BASE`; existing clear passwords are still read and the migration `EncryptLdapServerAdminPasswords` encrypts them. If `SECRET_KEY_BASE` changes the password must be typed again: `test_connection` says so, sign-in and import skip the server.
- `LdapServer` validates port (1..65535), priority (integer), auth field (required) and a unique host + base DN; servers are tried by priority, then id (#44, AUTH-072, AUTH-073). Every Labs server passes (2026-12-12).
- A refused OAuth sign-in shows a translated generic message without the email, and the callback no longer logs the provider's personal data (#41, AUTH-067, AUTH-069).
- `align_user` never saves a user with a blank email, and a blank email never reaches LDAP (#36, AUTH-056).
- One message per password confirmation error instead of two (#36, AUTH-057).
- An LDAP group whose name differs from an existing role only in letter case links that role instead of failing the sign-in with a 500 (#35, AUTH-055).
- LDAP sign-in and import strip and downcase the email and find the user in any letter case, so `Luigi@Example.com` no longer creates a second user; the migration `MergeCaseDuplicateUsers` merges existing copies into the oldest user (admin flag, roles, every foreign-key reference), leaving and reporting any copy a unique index won't let it move (none on the Labs databases, 2026-12-12) (#33, AUTH-052).
- **Security**: the LDAP sign-in log no longer prints the LDAP admin password (debug level) nor the user's email: servers are named `LDAP server <id> (<host>:<port>)` and `LdapServer#inspect` filters `admin_password` (#37, AUTH-061).
- An unreachable LDAP server is skipped (warning with its id, host and port) and the next one tried, instead of a 500 on every failed sign-in, web and API (#32, AUTH-050).
- A sign-in form without `user` fields answers like a wrong password (401) instead of 500 (#31, AUTH-048).
- The last unlocked admin can't be locked (until now the only admin could be, while non-admins were unlocked), with an en/it message; the unused `cannot_unlock_last_admin` key is now `cannot_lock_last_admin` (#28, AUTH-044).
- The last admin can't be destroyed (#29, AUTH-045).
- `Role#display_name` always returns a String: it reads `roles.<name>`, then the legacy top-level key only when it is a String (deprecated: move role translations under `roles:`), then the titleized name; `admin` returned a whole translation namespace (#27, AUTH-042).
- Nobody creates or destroys an `Action` through an Ability, whatever the admin flag or a role grants: `FinalAbilities::ThecoreAuthCommons` (until now an admin could destroy one, with every permission using it, outside RailsAdmin) (#26, AUTH-040).
- Unique indexes on `permissions (predicate_id, action_id, target_id)`, `role_users (role_id, user_id)` and `permission_roles (role_id, permission_id)`, with validations on the two link tables; the migration merges duplicates already stored (none on the Labs databases, 2026-12-12) (#25, AUTH-037, AUTH-039).
- In development, a code reload no longer leaves every user (admin included) without permissions until restart: the host's `Ability` gets the concern in `config.to_prepare` (#24, AUTH-036).
- `Predicate` accepts only `can` / `cannot` and `Action` only lowercase names; a stored permission with any other predicate is skipped and logged instead of raising `NoMethodError` on every request of its role (#23, AUTH-035).
- A permission's target names a model or is a Symbol, never another Ruby constant: a Target `file` now grants on `:file`, not on Ruby's `File` (#22, AUTH-034).

## [3.15.0] - 2026-12-12

### Added
- **`FinalAbilities`: rules the role permissions cannot lift** (#21, thecore_ui_rails_admin#36, AUTH-029). `Ability.new` now merges every class defined in the `FinalAbilities` module after the database role permissions, in name order. The module is empty here, so nothing changes until a gem defines a class in it (thecore_ui_rails_admin does, for its Settings and Action rules).

## [3.14.1] - 2026-12-11

### Fixed
- `Thecore::Seed.save_setting` logged `written` on every seed run for a key that is blank and seeded blank (every `smtp.*` key of thecore_backend_commons), and rewrote the row: such a key is now `kept` and untouched (AUTH-017).

## [3.14.0] - 2026-12-11

### Fixed
- **`Thecore::Seed.save_setting` with a blank value writes the row again** (thecore_auth_commons#15, AUTH-014): with thecore_settings >= 3.7.0 a read no longer creates a row, so `nil` / `""` seeds (every `smtp.*` key, `models_in_dashboard`, `after_sign_in_redirect_to_root_action`) left no row on a new database. Now a row with `raw: ""`; `false` is no longer treated as blank and is stored as `"false"`.
- **Seeded booleans are stored as `"true"` / `"false"`** (#16, AUTH-013), not `"t"` / `"f"`. The migration `ConvertSeededBooleans` converts existing rows holding exactly `"t"` or `"f"`. **Hosts:** run the migrations after updating.
- **The seed log no longer prints values** (#17, AUTH-017): `Seed setting <ns>: <key> written|kept` instead of `Saving setting if nil <ns>: <key> = <value>`, which showed secrets such as the VAPID private key.
- **`save_setting` reads the row, not the cached namespace** (#18, AUTH-018): a key deleted earlier in the same seed run is seeded again.
- **`seed_first_admin` leaves alone a non-admin user holding `admin@<BASE_DOMAIN>`** (#19, AUTH-025): it used to make them admin and replace their password. No admin is created then; the log says why.

### Added
- Tests for the whole "Seeds and first admin" seam (#20, AUTH-012..028).

## [3.13.1] - 2026-12-11

### Fixed
- **`User#has_role?`** (thecore_auth_commons#14, Behaviour inventory AUTH-011) answered false for every role: it compared `Role` records with a String. Now true when the user has a Role with that name, given as String or Symbol, in any letter case (Role names are unique in any case). **Hosts:** a workaround that queries `user.roles` directly can go back to `has_role?`; check any `has_role?` branch that was dead until now.

## [3.13.0] - 2026-12-09

### Added
- **Email OTP request limit** (thecore_auth_commons#13, Behaviour inventory AUTH-009): `OtpChallenge.issue` raises `OtpChallenge::RequestsExceeded` once an email was issued `ThecoreAuthCommons.otp_request_limit` codes (default 3; nil or 0 turns it off) within `ThecoreAuthCommons.otp_request_window` (default 30 minutes); the error carries `retry_at` (when the oldest counted code leaves the window) and `retry_after` (whole seconds until then, at least 1). Only codes actually issued count: an email the eligibility rule refuses still gets nil and counts nothing. Issues of one email are serialized by a PostgreSQL advisory lock, so racing requests cannot overrun the limit. **Hosts:** the limit is on by default; set both values in an initializer to change it.
- `OtpChallenge#discard` (AUTH-010): forgets a code the host could not deliver, so it neither counts toward the limit nor can be verified.

### Changed
- A new code **supersedes** the older challenges of the email (new column `otp_challenges.superseded_at`) instead of deleting them, so they can be counted; only the latest code verifies, as before. Rows older than the window are deleted at the next issue for the email. **Hosts:** run the migrations after updating.

## [3.12.1] - 2026-12-09

### Changed
- The `OtpChallenge` docs (class comment, README) and tests use a generic `access_code` as the example eligibility context instead of MyShop's `package_code` (thecore_auth_commons#13, review of private ticket 6901). No code change.

## [3.12.0] - 2026-12-09

### Added
- **Email OTP challenge** (thecore_auth_commons#13, Behaviour inventory AUTH-001..AUTH-008): `OtpChallenge.issue(email:, **context)` gives the subject that the host's `ThecoreAuthCommons.otp_eligibility` rule returns a six digit code (nil when the rule refuses or no rule is set); `OtpChallenge.verify(email:, otp:)` answers `:ok` with the subject once, or `:otp_invalid`, `:otp_expired` (5 minutes), `:otp_attempts_exceeded` (from the 3rd wrong code). Only the bcrypt digest is stored (new table `otp_challenges`, polymorphic subject), a new code replaces older ones of the same email, verification runs under a row lock. The gem sends no email and opens no session: the host does. Run the host's migrations after updating.
- `bcrypt` is a declared runtime dependency (it came only through Devise).

## [3.11.0] - 2026-12-06

### Changed
- On the ATOM CI line `atom-ci/v3` (thecore_auth_commons#12, thecore ADR 0011-0016): lint (rubocop on the shared base, offences frozen in `.rubocop_todo.yml` on 2026-12-06), the Dummy app suite on PostgreSQL with a SimpleCov floor (`.coverage-floor.yml`), brakeman and bundler-audit, the gem SBOM (CycloneDX, attached to this GitHub release with its `.sha256`) and the blocking licence gate, at every push, at release and nightly. Replaces the old test-and-publish workflow.
- The gemspec declares `rails >= 8.1, < 8.2`: Rails 7.2 is no longer supported (every release/3 host is on Rails 8.1). The Gemfile holds only `gemspec` and the dev/test gems; the gemspec's development dependencies (simplecov, database_cleaner, factory_bot, rubocop, rubocop-rspec, pg, actionmailer, activestorage, actionmailbox) are gone.
- `LoadRoutesBeforeWarden` calls `reload_routes_unless_loaded` unconditionally: the Rails 7.2 branch (no lazy routes) is gone with Rails 7.2.
- The Dummy app's test database is `THECORE_AUTH_COMMONS_TEST_DB` (default `thecore_auth_commons_test`), created and migrated by the test helper.

### Added
- The MIT licence: `LICENSE` and `spec.license = "MIT"` (thecore_auth_commons#10).
- `docs/BEHAVIOUR_INVENTORY.md`, empty, with the classification of the optional integrations (thecore ADR 0014).

## [3.10.0] - 2026-12-05

### Changed
- `BackgroundLdapImportJob` takes its queue from `ThecoreBackgroundJobs.queue_name(:default)` (still chosen at each enqueue) instead of its own copy of the rule: same `<COMPOSE_PROJECT_NAME>_default` / `notset_default`. `thecore_background_jobs ~> 3.2` is now a declared dependency (hosts already had it through `thecore_backend_commons`; no cycle). **Hosts:** nothing to change.

## [3.9.1] - 2026-12-05

### Fixed
- `BackgroundLdapImportJob` picks its queue at each enqueue: `<COMPOSE_PROJECT_NAME>_default`, `notset_default` when unset (thecore ADR 0017). Before, the name was fixed when the class loaded and without the variable it landed on `_default`, which the Solid Queue worker never polls. Installations that set the variable see no change.

## [3.9.0] - 2026-12-05

### Changed
- **The failed-login limit no longer uses Redis** (GitHub #11, thecore ADR 0017 stage 2). `LoginFailureThrottle` keeps its counters in memory (`ActiveSupport::Cache::MemoryStore`, thread-safe, keys still expire after 2 minutes), exact because every installation runs one Puma process; a restart resets them. `REDIS_URL` and `THECORE_LOGIN_THROTTLE_REDIS_URL` are no longer read, so the limit also works when Redis is down (before, it failed open). Same limit, same window, same 401/429 responses. **Hosts:** nothing to change; `THECORE_LOGIN_THROTTLE_REDIS_URL` can be removed from env files. This gem never depended on the `redis` gem; a host can drop its own `redis` gem once `thecore_backend_commons` ships Solid Cable (thecore_backend_commons#11) and nothing else of its own uses it (`thecore_background_jobs`' first-boot import uses `redis-client`).

## [3.8.3] - 2026-11-30

### Security
- **OAuth starts only with a POST** (GitHub #9). The request phase (`/users/auth/:provider`) no longer accepts GET: `config/initializers/omniauth.rb` dropped `allowed_request_methods = [:get, :post]` and `silence_get_warning`, back to OmniAuth 2's default. The CSRF check on the start (omniauth-rails_csrf_protection, from thecore_ui_commons) covers POST only, so with GET any page could start a sign-in in a visitor's browser. **Hosts:** Devise's "Sign in with …" button is already a POST with the token and keeps working; a custom link to `/users/auth/:provider` must become a `button_to` or a form with the authenticity token. Callbacks are unchanged.

## [3.8.2] - 2026-11-26

### Fixed
- **The first sign-in of a process is no longer refused** (private ticket 6329). With `config.eager_load` off (development, tests outside CI) Rails >= 8.0 draws the routes on the first request, inside the router, and only then does Devise register Warden's strategies; Warden had already copied its config, with none, so the first request's sign-in got 401 with the right password and an open session looked signed out once. `ThecoreAuthCommons::LoadRoutesBeforeWarden`, right before `Warden::Manager`, loads the routes first. Production (eager load) and Rails 7.2 were not affected; there the middleware only passes the request on.

## [3.8.1] - 2026-11-26

### Security
- `User#check_password_and_confirmation_equal` (a `validate` callback) is `private` (private ticket 6314): a callback is lifecycle, not API, and the API's `a[methods]` could call it. It still validates as before.

## [3.8.0] - 2026-11-25

### Security
- **Failed-login limit per IP** (private ticket 6052). `ThecoreAuthCommons::LoginFailureThrottle`, a middleware right after `ActionDispatch::RemoteIp`: after `THECORE_LOGIN_FAILURES_PER_MINUTE` (default 20, `0` = off) failed attempts in the current minute from one IP, `POST /users/sign_in`, `POST /api/vN/authenticate` and the OAuth callbacks answer 429 (`Retry-After`, JSON on `/api/`) until the minute ends. Only failures count (401, or an OAuth callback refused), so the right password is never limited, behind a NAT either. X-Forwarded-For counts only from a trusted proxy. Counters in Redis (`THECORE_LOGIN_THROTTLE_REDIS_URL`, else `REDIS_URL`; fails open if Redis is down), in memory without it, nowhere in the test environment unless a test sets `LoginFailureThrottle.store`.
- **`ldap_servers.admin_password` is write-only** (private ticket 6084, host ADR 0046 point 10): never serialized (`serializable_hash` drops it whatever `only`/`methods` ask, and ignores `methods:`), not in `ransackable_attributes`, a RailsAdmin `:password` field (edit only, blank keeps it), declared in `LdapServer.write_only_attributes` (model_driven_api >= 3.17.0 keeps it out of v3), and its index is dropped (migration `RemoveAdminPasswordIndexFromLdapServers`).

### Changed
- Requires `thecore_settings` >= 3.1.0 (write-only Secret settings).

## [3.6.5] - 2026-11-24

### Fixed
- `LdapServer#test_connection` raised `Errno::ECONNREFUSED` for a host that refuses the connection: net-ldap raises the bare `SystemCallError` for a single host, not a `Net::LDAP::Error`. It is now a failure with the reason, like the other connection errors (thecore_ui_rails_admin#17).
- The "no admin credentials" reason is translated (`ldap_server.test_connection.no_admin_credentials`, en + it).

## [3.6.4] - 2026-11-24

### Fixed
- **`LdapServer#test_connection` reports the outcome** (thecore_ui_rails_admin#17). It returns an `LdapServer::ConnectionResult` (`success?`, `message`) instead of nothing: a refused admin bind is a failure with the server's reason (it used to look like success), and missing admin credentials or an unreachable/unresolvable host are failures with a message instead of a raised `Net::LDAP` error.

## [3.6.3] - 2026-10-28

### Security
- **OAuth login no longer grants admin** (private ticket 5837) — `check_user` used to set `admin = true` for every Google/Entra login and regenerate the password on each one. New OAuth users are now created without admin or roles; an existing user keeps password, admin flag and `auth_source` (only `name`/`surname` are refreshed). It returns `nil` for a blank email or an unsavable user instead of an unsaved record, and no longer crashes on a `User` without `name`/`surname` columns.

## [3.6.2] - 2026-10-28

### Security
- **No fixed admin password at seed time** — without `ADMIN_PASSWORD` the seed used to create the first admin with `Change#1`. It now generates a random password (`SecureRandom`) and writes it to `storage/admin_initial_password` (`0600`, never overwritten, never logged). Only new installations are affected: the admin is still created only when none exists.
- `generate_secure_password` draws from `SecureRandom`.

## [3.5.14] - 2026-09-08

### Fixed
- **`lib/thecore_auth_commons.rb` require order** — `activerecord-nulldb-adapter` reaches into `ActiveRecord::ConnectionAdapters::SqlTypeMetadata::Deduplicable`, which isn't guaranteed loaded yet under a bare, non-Rails-booted require chain (e.g. `model_driven_api`'s plain minitest path), raising `NameError: uninitialized constant ...Deduplicable`. Now requires `active_record` first.
- Own dummy test app boot: added missing `actionmailer`/`activestorage` dev dependencies (the dummy `test.rb` config references both, but `rails/all` silently swallows their railtie `require` in a `rescue LoadError` when absent), relaxed the `sqlite3` dev dependency pin (conflicted with activerecord 8.x's own `>= 2.1` requirement), forced SQLite for this gem's own tests (matching `thecore_ui_commons`'s pattern, so the ambient devcontainer `DATABASE_URL` doesn't leak in), and added the dummy app's own `Ability` stub (matching `thecore_ui_rails_admin`'s precedent). None of this affects the published gem's runtime behavior.
