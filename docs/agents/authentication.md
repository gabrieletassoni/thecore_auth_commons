# Authentication

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (login flow, LDAP group mapping, OAuth2, seeds, LdapServer removal, Devise 5). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## Login flow

`Users::SessionsController#create`:
1. Try Devise local auth (`warden.authenticate`).
2. On failure, try `Ldap::Authenticator#authenticate` — iterates `LdapServer.all` (ordered by `priority`), admin-binds, searches for the user by `auth_field`, then binds as the user DN to verify credentials.
3. On LDAP success, calls `ThecoreAuthCommons.align_user` which find-or-initializes the User, maps LDAP attributes to model fields, assigns roles from `memberOf` groups, and saves with `validate: false`.
4. If both fail, renders the login form with `401`.

## Locked users

`users.locked` (set from RailsAdmin) is enforced by `User#active_for_authentication?` (`super && !locked?`), since 3.7.0. Devise asks it on every web login (local, LDAP, OAuth: `sign_in` runs Warden's `after_set_user` hook) and on every request of an open session, so a user locked mid-session is signed out at the next request. On the sign-in form `Users::SessionsController#process_action` catches Devise's refusal (`throw :warden` from the `after_set_user` hook) around the whole `create` request, callbacks included: the first `current_user` of the request (a host before_action such as thecore_ui_commons' `reject_locked!`, before `create` even runs) already authenticates the form params (3.7.1; 3.7.0 caught it only inside `create`, so on a real host the 302 remained). It then turns off params authentication for the rest of the request, so a locked user gets exactly the wrong-password answer (401 + `devise.sessions.invalid`), never the failure app's 302, which would tell the password was right. Elsewhere (OAuth callback, open session) the failure app shows `inactive_message` `:user_locked` (`devise.failure.user_locked`, en + it, same words as a wrong password). Never `:locked`: that is Devise's lockable key, and hosts and devise-i18n translate it as "Your account is locked." (the test stores that text to guard it). model_driven_api (API login, each JWT request, OAuth callback), thecore-example-overrides (M2M token) and thecore_backend_commons (ActionCable) ask the same predicate: keep it the single place where "may this user authenticate" is decided. Before 3.7.0 `locked` was checked nowhere (private ticket 6051). Covered by `test/locked_user_web_login_test.rb`; the dummy app mounts `devise_for :users` and a signed-in-only `root` for it, and its `ApplicationController` reads `current_user` in a before_action as host apps do.

## LDAP group → role mapping

`align_user` reads `entry[:memberOf]`, extracts the CN (`group.split(",").first.split("=").last`), and calls `Role.find_or_create_by(name: group_name)`. Groups named `Administrators`, `Domain Admins`, `Schema Admins`, `Enterprise Admins`, `admins`, `administrators` also set `user.admin = true` (only promotes, never demotes an existing admin).

## OAuth2

Providers registered only when the relevant env vars are all present (`entra_id_vars?` / `google_oauth2_vars?`). `check_user(email, name, surname, provider)` gets the email the provider verified, never one from request params (callers pass `request.env['omniauth.auth']`'s). It finds the user by email (stripped and downcased) and creates them if missing, with `auth_source = provider`, a random secure password, no admin and no roles. An existing user only gets `name`/`surname` updated: password, `admin` and `auth_source` are untouched, so a local password keeps working. `name`/`surname` are set only when the host's `User` has them. It returns `nil` for a blank email or a user that can't be saved (e.g. a host validation OAuth can't satisfy), and callers treat `nil` as "not registered". Until 3.6.2 it set `admin = true` on every OAuth login and rewrote the password each time (private ticket 5837). Covered by `test/check_user_test.rb`. Uses `omniauth-entra-id` and `omniauth-google-oauth2`.

Only a POST starts the request phase (`/users/auth/:provider`, Devise's OmniAuth prefix): OmniAuth 2's default `allowed_request_methods = [:post]`, since 3.8.3 (GitHub #9). Until 3.8.2 `config/initializers/omniauth.rb` also allowed GET (and silenced its warning), and the CSRF check on the start (omniauth-rails_csrf_protection, required by thecore_ui_commons) covers POST only, so any page could start a sign-in in a visitor's browser. Devise's "Sign in with …" control (`devise/shared/_links`) is a `button_to`, a POST with the token; a host's own link must be a `button_to` or a form too. Covered by `test/omniauth_request_methods_test.rb` (a real Google strategy against the global config; the dummy has no omniauth-rails_csrf_protection, so the token check there is OmniAuth's default validator, and the Rails one is tested in thecore_ui_commons).

## Seeds

Run `rails db:seed` (or `rails thecore_auth_commons:db:seed` in host context). Creates:
- Admin user `admin@BASE_DOMAIN` (env var, default `example.com`), via `ThecoreAuthCommons.seed_first_admin`, only when no admin exists (keep this guard: existing installations must not change). Password: `ADMIN_PASSWORD` if set, else `generate_secure_password` written to `storage/admin_initial_password` (`File::EXCL`, `0600`), logged as its path only, never the value. An existing file is never overwritten: the admin is then not created and the log says so (the entrypoint reseeds on every start, so that line repeats until someone deletes the file). If the save fails the file is deleted and the error re-raised, so no stale file blocks the next seed. Until 3.6.1 the fallback was a fixed `Change#1` on every installation without `ADMIN_PASSWORD`. Covered by `test/seed_first_admin_test.rb`.
- `Predicate`: `can`, `cannot`
- `Action`: `manage`, `create`, `read`, `update`, `destroy`
- `Target`: `all` + each `ApplicationRecord.subclass` underscored — so **seeds must run after all models are loaded** (Zeitwerk eager-loads first).

## LdapServer destroy keeps its users

- **LdapServer destroy keeps its users**: `after_destroy :turn_users_into_local_users` sets `auth_source = "local"` (via `update_all`) on every `User` whose `auth_source == "ldap #{id}"`; record, roles and everything else stay as they were, and logging in again needs a local password set by hand. Until 3.6.0 it destroyed those users instead, and that stripped their roles even when the destroy was refused: a `User`'s `dependent: :destroy` children (`role_users`) go before a later `before_destroy` guard (the host's "user has logged time" guard) aborts, and the abort's rollback is swallowed inside the `LdapServer`'s own transaction (a nested `transaction` without `requires_new`), so the user survived without roles. Covered by `test/ldap_server_removal_test.rb`.

## Devise 5 (3.6.0)

Requires `devise >= 5.0.4, < 6` (was `~> 4.8`) for CVE-2026-40295: with `:timeoutable` (which `User` uses), Devise <= 5.0.3 redirected a non-GET request hitting an expired session to the unvalidated, attacker-controlled `Referer` (open redirect). The confirmable race (CVE-2026-32700) does not apply (`User` has no `:confirmable`). No removed Devise 5 API is used anywhere in the ecosystem; host-app checks (session + JWT login, 29 auth routes with and without Google/Entra providers) are identical on 4.9.4 and 5.0.4. The host's `test/integration/devise_timeout_open_redirect_test.rb` reproduces the CVE (red on 4.9.4).

## First request of a process: routes before Warden (3.8.2)

With `config.eager_load` off (development, tests outside CI) Rails >= 8.0 draws the routes lazily, inside the router, on the first request. Devise registers Warden's strategies (`rememberable`, `database_authenticatable`) only when the routes load (`Devise.configure_warden!`), but `Warden::Proxy` copies the manager's config (`manager.config.dup`) when the request enters `Warden::Manager`, before the router. So the first request's Warden had no strategy: a sign-in that was the process's first request was refused (401) with the right password, and an open session looked signed out once (private ticket 6329). `ThecoreAuthCommons::LoadRoutesBeforeWarden` (`lib/thecore_auth_commons/load_routes_before_warden.rb`), inserted right before `Warden::Manager`, calls `Rails.application.reload_routes_unless_loaded` first: the routes still load on the first request, one middleware earlier; afterwards, and in production (eager load draws them at boot), it returns at once. The cold sign-in is proven end to end in the host (`test/integration/first_request_sign_in_test.rb`, a fresh process). Never read `Devise.mappings` to probe this state: it loads the routes.

## LdapServer#test_connection

`LdapServer#test_connection` binds as `admin_user` and returns an `LdapServer::ConnectionResult` (`success?`, `message`): the server's reason for a refused bind, the `Net::LDAP::Error` message for a host it cannot reach or resolve, and the translated `ldap_server.test_connection.no_admin_credentials` (without contacting it) when either is blank, so anonymous bind always reports a failure here. It never raises a `Net::LDAP::Error` or a `SystemCallError`: net-ldap raises the bare `Errno::ECONNREFUSED` (not a `Net::LDAP::Error`) for a single host that refuses the connection (fixed in 3.6.5). Until 3.6.4 it returned nothing (a refused bind looked like success) and raised for the other two cases; `thecore_ui_rails_admin`'s `test_ldap_server` action shows the result (thecore_ui_rails_admin#17). Covered by `test/ldap_server_test_connection_test.rb`.

## Failed-login limit per IP (3.8.0)

`ThecoreAuthCommons::LoginFailureThrottle` (`lib/thecore_auth_commons/login_failure_throttle.rb`, private ticket 6052) is inserted by the engine right after `ActionDispatch::RemoteIp`. It watches `POST /users/sign_in`, `POST /api/vN/authenticate` (model_driven_api) and `/users/auth/:provider/callback`. A **failure** is a 401 response (wrong password or locked user, web and API) or an OAuth callback that OmniAuth fails or that sends back to the sign-in form; it is only known from the response, which is why this is a middleware and not a rack-attack rule. After `THECORE_LOGIN_FAILURES_PER_MINUTE` (default 20; `0` turns it off) failures within the current clock minute from one IP, every attempt on those routes from that IP answers 429 with `Retry-After` (JSON under `/api/`, plain text otherwise) until the minute ends. Successful logins are never counted, so users behind one NAT and integrations that sign in often are unaffected: this is the release/3, backward-compatible part of host ADR 0040 point 5; per-account suspension and uniform messages stay on release/4.

The IP is the connection's peer; only when the peer is a trusted proxy (`config.action_dispatch.trusted_proxies`, private networks by default) is it `request.remote_ip`, read from X-Forwarded-For. Rails' `remote_ip` alone believes an X-Forwarded-For sent straight to Puma, so a forged header would get a fresh count per request. Read `PATH_INFO` before calling the app: Warden's failure app rewrites it to `/unauthenticated`.

Counters live in memory (GitHub #11, thecore ADR 0017 stage 2): an `ActiveSupport::Cache::MemoryStore` (thread-safe, keys expire in 2 minutes), built once per process under a mutex so the first concurrent requests share it. The count is exact because every installation runs one Puma process; a restart resets it, which is accepted. Redis is never read: `REDIS_URL` and `THECORE_LOGIN_THROTTLE_REDIS_URL` are ignored (until then the counters were in Redis and the limit failed open when it was down). Never add a shared store back without revisiting ADR 0017: a second Puma process would split the count. In the test environment the default store is a `NullStore` (nothing counted), so host and ATOM suites that fail logins often are unaffected; `test/login_failure_throttle_test.rb` sets a `MemoryStore`.

## LdapServer admin_password is write-only (3.8.0)

`ldap_servers.admin_password` is read only by `Ldap::Authenticator`, the LDAP import and `LdapServer#test_connection` (private ticket 6084, host ADR 0046 point 10). `LdapServer#serializable_hash` removes it whatever `only`/`except` ask and drops `methods:` (`attributes` and friends would carry it), `LdapServer.ransackable_attributes` leaves it out (no `q[admin_password_*]` oracle, no sort), RailsAdmin edits it as a `:password` field (shown only in the edit form, empty, and a blank submit keeps the stored value) and its index is gone. Not encrypted: that is release/4. Covered by `test/ldap_server_admin_password_test.rb`.

## Email OTP challenge (#13)

`OtpChallenge` (`app/models/otp_challenge.rb`, table `otp_challenges`, Behaviour inventory AUTH-001..AUTH-008): passwordless access by a six digit code emailed to a subject.

- **Eligibility is the host's**: `ThecoreAuthCommons.otp_eligibility = ->(email:, **context) { subject_or_nil }` (an initializer). Nil, the default, issues no code. The subject is polymorphic: any record the host picks.
- `OtpChallenge.issue(email:, **context)` returns the challenge (its `otp` readable in memory only, for the email) or nil, the one generic refusal (`invalid_credentials` for the caller). Only the bcrypt digest is stored; valid 5 minutes (`VALIDITY`); a new code for an email deletes every earlier one, spent ones included. Emails are compared lower-cased and stripped.
- `OtpChallenge.verify(email:, otp:)` returns `[:ok, subject]` once, then `[:otp_invalid, nil]`; `:otp_invalid` for a wrong code or no challenge, `:otp_attempts_exceeded` from the 3rd wrong code on (`MAX_ATTEMPTS`), `:otp_expired` after 5 minutes. It runs under a row lock.
- **This gem sends no email and opens no session**: the host emails `challenge.otp` (delivered now: it is never stored in clear) and, on `:ok`, opens the session, e.g. with model_driven_api's `Api::SubjectSession`, which sits above this gem and is never referenced here (no upward references).
- No rate limit on `issue` yet: each call sends an email and resets the attempts with a new code.
