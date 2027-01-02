# Behaviour inventory: thecore_auth_commons

- **ATOM**: thecore_auth_commons, release line 3 (3.17.0)
- **Last full audit**: 2026-12-12 (3.15.0)
- **Seams**: [Authorization, abilities and DB permissions](#authorization-abilities-and-db-permissions) (confirmed, #22-#29) · [Final abilities](#final-abilities) (confirmed, ui_ra #36) · [Local and LDAP sign-in](#local-and-ldap-sign-in) (confirmed, #31-#37) · [OAuth sign-in](#oauth-sign-in) (confirmed, #39-#41) · [LDAP servers](#ldap-servers) (confirmed, #43-#46) · [LDAP user import](#ldap-user-import) (confirmed, #48-#51) · [Failed-login limit](#failed-login-limit) (confirmed, #53, #58, #64) · [Routes before Warden](#routes-before-warden) (confirmed) · [Seeds and first admin](#seeds-and-first-admin) (confirmed) · Email OTP challenge (confirmed, #13) · User roles (`has_role?` only, #14)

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

## Authorization, abilities and DB permissions

How a request's `Ability` is built and what the permission tables accept.
`Abilities::ThecoreAuthCommons` (`config/initializers/abilities.rb`, the base rules);
`ThecoreAuthCommonsCanCanCanConcern` (`config/initializers/concern_cancancan.rb`), included into the
host's `Ability` by `config/initializers/after_initialize.rb` (which also eager-loads every namespace
in development, internal); the models `Permission`, `PermissionRole`, `Predicate`, `Action`,
`Target`, `Role`, `RoleUser` and the admin/locked validations of `User`. The last layer,
`FinalAbilities`, has its own section ([Final abilities](#final-abilities), AUTH-029).
Probed in the Dummy app on PostgreSQL (2026-12-12); AUTH-036 probed in the MyApp ACME host in
development.

Callers outside this gem:
- every release/3 host's `app/models/ability.rb` (11 hosts): an empty `initialize`, or none
  (myshop-globex), that the concern replaces;
- `Abilities::*` classes merged in layer 2: thecore_backend_commons, thecore_background_jobs,
  thecore_ui_commons, thecore_ui_rails_admin, thecore_print_commons, thecore-example-items-common,
  thecore-example-items-importer, thecore-example-check-items, corporate-printers, zpl_management,
  spot_delivery_receipts, myshop_models (two), myapp;
- `FinalAbilities::ThecoreUiRailsAdmin` (thecore_ui_rails_admin 3.11.0: `cannot` create, destroy,
  show Settings; create, destroy, update, edit, show `Action`);
- model_driven_api `Api::V2` / `Api::V3::ApplicationController` (`authorize!`, `accessible_by`),
  thecore_ui_rails_admin `RailsAdmin::Config.authorize_with :cancancan`;
- `Ability.new(user)` directly: myapp `Endpoints::Task` and `Endpoints::TimeTable`, MyApp ACME
  `lib/pdf_action_authorization.rb` and `config/initializers/task_concern.rb`;
- writers of permission rows: myapp `db/seeds.rb` (Pianificatore, Manutentore, File manager:
  `Predicate.find_by!`, `Target.find_by!`, `Permission.find_or_create_by!`,
  `PermissionRole.find_or_create_by!`), MyApp ACME `lib/agent_reader.rb` (Targets named
  `model.to_s.underscore`, `can read` per model).

| id | risk | status | test |
| --- | --- | --- | --- |
| AUTH-030 | security | confirmed | `test/abilities_test.rb` |
| AUTH-031 | security | confirmed | `test/abilities_test.rb` |
| AUTH-032 | security | confirmed | `test/abilities_test.rb` |
| AUTH-033 | security | confirmed | `test/abilities_test.rb` |
| AUTH-034 | host contract | confirmed | `test/abilities_test.rb` |
| AUTH-035 | security | confirmed | `test/permission_vocabulary_test.rb` |
| AUTH-036 | other | confirmed | `test/ability_reload_test.rb` |
| AUTH-037 | data integrity | confirmed | `test/permission_links_test.rb` |
| AUTH-038 | data integrity | confirmed | `test/role_test.rb` |
| AUTH-039 | data integrity | confirmed | `test/permission_links_test.rb` |
| AUTH-040 | data integrity | confirmed | `test/abilities_test.rb`, `test/permission_links_test.rb` |
| AUTH-041 | other | confirmed | `test/permission_vocabulary_test.rb` |
| AUTH-042 | other | confirmed | `test/role_test.rb` |
| AUTH-043 | security | confirmed | `test/user_admin_test.rb` |
| AUTH-044 | security | confirmed | `test/user_admin_test.rb` |
| AUTH-045 | security | confirmed | `test/user_admin_test.rb` |
| AUTH-097 | security | confirmed | `test/log_tables_test.rb` |
| AUTH-098 | host contract | confirmed | `test/self_editable_user_attributes_test.rb` |

**AUTH-030 Admin base rules.** Given a user with `admin: true` and no role, when `Ability.new(user)`,
then `can?(:manage, :all)`, `cannot?(:create, Action)`, `can?(:update, action)` for an existing
`Action` (destroying one is refused to everybody, AUTH-040), `cannot?(:destroy, user)` (itself) and
`can?(:destroy, other_user)`.

**AUTH-031 Nobody else gets anything from the base.** Given a non-admin user with no role, when
`Ability.new(user)`, then it grants nothing (no `can` rule: `cannot?(:read, User)`, not even its own
record; the only rules are the final `cannot`s every Ability carries); given `nil` (no session),
`Ability.new(nil)` grants nothing and does not raise; every `Abilities::*` and `FinalAbilities::*`
class still receives the user (or `nil`).

**AUTH-032 Layer order.** When `Ability.new(user)`, then the layers apply in this order, the last
winning on a conflict: `Abilities::ThecoreAuthCommons`; every other class in `Abilities`, in
`Abilities.constants(false)` order; the user's role permissions; every class in `FinalAbilities`,
in name order. Given an admin whose role has `cannot read user`, then `cannot?(:read, User)` and
still `can?(:read, Role)`. A constant in `Abilities` that is not a class is skipped.

**AUTH-033 Role permissions.** Given a user with several roles, when `Ability.new(user)`, then every
`Permission` of every role applies once per link, in `permissions.id` order, whatever the order the
roles were assigned: `can manage user` (lower id) then `cannot destroy user` (higher id) gives
`cannot?(:destroy, User)` and `can?(:update, User)`; `cannot update role` (lower id) then
`can manage role` (higher id) gives `can?(:update, Role)`. A change to the rows applies from the
next `Ability.new` (every request), with no restart.

**AUTH-034 Target names.** Given a permission whose `Target.name` is N, when it is applied, then
the subject is the model `N.classify` names, or the Symbol `N` when that is not an
`ActiveRecord::Base` subclass: `user`, `users` and `User` → `User`; `role_user` → `RoleUser`;
`thecore_settings/setting` → `ThecoreSettings::Setting`; `all` → `:all`; `dashboard` →
`:dashboard`; `nonexistent_thing` → `:nonexistent_thing`; `file` → `:file`. Fixed in 3.16.0
([#22](https://github.com/gabrieletassoni/thecore_auth_commons/issues/22)): before it, a name that
was any other Ruby constant applied to it (`file` → `File`).

**AUTH-035 Predicate and Action names.** When a `Predicate` is saved, then its name must be `can` or
`cannot`; when an `Action` is saved, its name must be present and have no uppercase letter
(`bulk_delete` yes, `Read` no). Given a stored permission whose predicate is anything else (saved
before the validation), when an `Ability` is built, then that permission is skipped and logged at
warn (`Permission <id> skipped: predicate "foo" is not can or cannot (action "read", target
"user")`), the others apply, nothing raises. Fixed in 3.16.0
([#23](https://github.com/gabrieletassoni/thecore_auth_commons/issues/23)): before it, any predicate
name was called on the Ability (`foo` raised `NoMethodError` on every request of the role) and
`Read` granted only `:Read`.

**AUTH-036 Code reload in development.** Given a development server with reloading on, when the code
reloads (any file changed) and `Ability` becomes a fresh class with the host's empty `initialize`,
then `config.to_prepare` includes the concern again: an admin still `can?(:manage, :all)` and every
role permission still applies. Fixed in 3.16.0
([#24](https://github.com/gabrieletassoni/thecore_auth_commons/issues/24)): before it, the concern
was included once in `after_initialize` and a reload left every user, admin included, with 0 rules
until the server restarted (MyApp ACME: 26 rules before `reload!`, 0 after).

**AUTH-037 Permission rows.** Given a predicate, action and target, when `Permission.create`, then
predicate, action and target are required, a second permission with the same three is invalid
(`Predicate has already been taken`), and the database refuses it too (unique index on
`predicate_id, action_id, target_id`). Fixed in 3.16.0
([#25](https://github.com/gabrieletassoni/thecore_auth_commons/issues/25)): before it only the
validation stood; the migration `AddUniqueIndexesToPermissionLinks` merges stored duplicates (their
role links move to the oldest permission, then the copies go).

**AUTH-038 Role rows.** When `Role.create(name:)`, then a blank name is invalid and a name equal to an
existing one in any letter case (`DUP` when `dup` exists) is invalid; the database has a unique
index on `roles.name` (case-sensitive).

**AUTH-039 Duplicate links.** Given a permission already linked to a role, when it is linked again
(`role.permissions << permission`), then `ActiveRecord::RecordInvalid` (`Permission has already been
taken`) and the database refuses it too (unique index on `permission_roles (role_id, permission_id)`).
A role may be linked to the same user more than once (`role_users` has no uniqueness): hosts tell the
links apart with their own columns (MyApp's `task_type_id`, one link per task type). Fixed in 3.16.0
([#25](https://github.com/gabrieletassoni/thecore_auth_commons/issues/25)): before it a second
permission link was stored; the migration keeps the oldest link of each pair. Changed in 3.16.1: 3.16.0
also made `role_users` unique and its migration deleted repeated user links, which broke MyApp's
per-task-type bindings; 3.16.1 leaves `role_users` alone and `DropUniqueIndexOnRoleUsers` removes that
index where 3.16.0 created it (confirmed by the maintainer, 2026-12-12).

**AUTH-040 Cascades.** When a `Predicate`, `Action` or `Target` is destroyed, then its `Permission`s
and their `PermissionRole`s are destroyed; when a `Role` is destroyed, its `RoleUser` and
`PermissionRole` rows go and its `Permission`s stay; when a `Permission` is destroyed, its
`PermissionRole`s go; when a `User` is destroyed, its `RoleUser`s go. No `Ability` lets anyone create
or destroy an `Action`, an admin or a role with `can manage all` included
(`FinalAbilities::ThecoreAuthCommons`); updating one stays allowed. Fixed in 3.16.0
([#26](https://github.com/gabrieletassoni/thecore_auth_commons/issues/26)): before it an admin could
destroy `Action` rows outside RailsAdmin (only `create` was refused, and only for admins).

**AUTH-041 Permission display name.** When `permission.display_name`, then predicate, action and the
target's plural model name, translated with a titleized fallback, joined by spaces: `Can Update
Users`, `Can Manage Time Table`, `Cannot Foo Bar All`; in Italian `Può Modificare Utenti`.

**AUTH-042 Role display name.** When `role.display_name`, then the translation
`roles.<name.parameterize.underscore>`, else the legacy top-level key of that name when it is a
String (deprecated), else the titleized name; always a String: `Pianificatore` with
`roles.pianificatore: Planner` → `Planner`; `Pianificatore Senior` → `Pianificatore Senior`;
`admin` → `Admin`. Fixed in 3.16.0
([#27](https://github.com/gabrieletassoni/thecore_auth_commons/issues/27)): before it only the
top-level key was read, and a name equal to a translation namespace returned it (`admin` → a Hash).

**AUTH-043 Last admin.** Given exactly one user with `admin: true`, when it is saved with
`admin: false`, then it is invalid: `Administrator? at least one user must be an administrator`.

**AUTH-044 Locking.** Given a user being saved with `locked: true`, then it is refused when it is the
last unlocked admin (`at least one administrator must stay unlocked`, Italian `almeno un
amministratore deve restare sbloccato`); any other user, and an admin while another admin stays
unlocked, can be locked. Fixed in 3.16.0
([#28](https://github.com/gabrieletassoni/thecore_auth_commons/issues/28)): before it the refusal
came only for the last unlocked user of any kind (the only admin could be locked while non-admins
were unlocked), and its message had no translation.

**AUTH-045 Destroying the last admin.** Given exactly one admin, when it is destroyed, then the destroy
is refused (`false`, base error `at least one user must be an administrator`) before anything of it
goes (its roles stay); another admin, when there are two, can be destroyed. Fixed in 3.16.0
([#29](https://github.com/gabrieletassoni/thecore_auth_commons/issues/29)): before it the model let
the only admin go (0 admins left).

**AUTH-097 Log tables are for admins.** Given a model whose class name ends in `Log` (`ImportLog`,
`IntegrationLog`, `SystemLog`, …; `Catalog` is not one), when an `Ability` is built for a non-admin
user or for no user, then it cannot manage that model (no read, no write), whatever a role grants,
`can manage all` included (`FinalAbilities::ThecoreAuthCommons`); an admin manages it. So log tables
show in RailsAdmin and answer through the API only to admins. New in 3.17.0
([#56](https://github.com/gabrieletassoni/thecore_auth_commons/issues/56), maintainer's decision
2026-12-12).

**AUTH-098 Self-editable User attributes.** Given nothing registered, a non-admin cannot update any
User, their own included (as before). Given `ThecoreAuthCommons.allow_self_edit(:plant_id)` (a SPOT
ATOM or the host), every signed-in user can update `plant_id` on their own record only: not `email`
nor any other attribute, not another user's record; an admin still manages every user. Registering a
privilege or identity column (`email`, `admin`, `roles`…), a Devise/LDAP/OAuth column or a name with password/token/secret raises
`ArgumentError`. The JSON API enforces the attribute list from model_driven_api 3.26.0 (MDA-141). New
in 3.18.0 ([#57](https://github.com/gabrieletassoni/thecore_auth_commons/issues/57), maintainer's
decision 2026-12-15; MyShop `PUT users/<me> {user:{plant_id}}`).

## Local and LDAP sign-in

The web sign-in form and the password checks behind it. `Users::SessionsController#create`
(`app/controllers/users/sessions_controller.rb`): Devise's local strategy first, then
`Ldap::Authenticator#authenticate` (`app/services/ldap/authenticator.rb`), which on success calls
`ThecoreAuthCommons.align_user` (`lib/thecore_auth_commons.rb`, shared with
[LDAP user import](#ldap-user-import)); `User`'s Devise modules, password and email validations and
`authenticate` (`app/models/user.rb`). The locked-user refusal is covered by
`test/locked_user_web_login_test.rb` (private ticket 6051) and listed here as AUTH-047.
`generate_secure_password` belongs to [Seeds and first admin](#seeds-and-first-admin).
Probed in the Dummy app on PostgreSQL (2026-12-12) with a stubbed `auth_on_single_server` for the
LDAP answers and a real unreachable server (127.0.0.1:1); the `name`/`surname`/`phone`/`code`
mapping is read only (the Dummy `users` table has none of them); AUTH-061 probed in the MyApp
ACME host too.

Callers outside this gem:
- thecore_ui_commons `config/routes.rb`: `devise_for :users, controllers: { sessions: "users/sessions" }`
  (plus `omniauth_callbacks` when OAuth is configured) and `root to: "devise/sessions#new"`;
- each host's `config/initializers/devise.rb`: `case_insensitive_keys = [:email]`,
  `strip_whitespace_keys = [:email]` (MyApp ACME: both; the Dummy app copies them);
- model_driven_api `AuthenticateUser#api_user` (API login): `User#authenticate`, then
  `Ldap::Authenticator.new(email:, password:).authenticate`, then `active_for_authentication?`;
- thecore_ui_rails_admin `test_ldap_server` member action: `Ldap::Authenticator#auth_on_single_server`;
- thecore_background_jobs `AdminConstraint` (`warden.authenticate(scope: :user)` for `/jobs`);
- `LoginFailureThrottle` (this gem) counts the 401 answers of `POST /users/sign_in`, not a 500.

| id | risk | status | test |
| --- | --- | --- | --- |
| AUTH-046 | security | confirmed | `test/sign_in_test.rb` |
| AUTH-047 | security | confirmed | `test/sign_in_test.rb`, `test/login_failure_throttle_test.rb` |
| AUTH-048 | other | confirmed | `test/sign_in_test.rb` |
| AUTH-049 | external integrations | confirmed | `test/ldap_sign_in_test.rb` |
| AUTH-050 | external integrations | confirmed | `test/ldap_sign_in_test.rb` |
| AUTH-051 | security | confirmed | `test/align_user_test.rb` |
| AUTH-052 | data integrity | confirmed | `test/ldap_sign_in_test.rb`, `test/merge_case_duplicate_users_test.rb` |
| AUTH-053 | host contract | confirmed | `test/align_user_test.rb` |
| AUTH-054 | security | confirmed | `test/align_user_test.rb` |
| AUTH-055 | external integrations | confirmed | `test/align_user_test.rb` |
| AUTH-056 | data integrity | confirmed | `test/align_user_test.rb` |
| AUTH-057 | security | confirmed | `test/user_password_confirmation_test.rb`, `test/user_validations_test.rb` |
| AUTH-058 | data integrity | confirmed | `test/user_validations_test.rb` |
| AUTH-059 | security | confirmed | `test/user_validations_test.rb` |
| AUTH-060 | host contract | confirmed | `test/user_validations_test.rb` |
| AUTH-061 | security | confirmed | `test/ldap_sign_in_test.rb` |
| AUTH-095 | security | confirmed | `test/align_user_test.rb` |
| AUTH-096 | security | confirmed | `test/align_user_test.rb` |

**AUTH-046 Local sign-in.** Given a user `mario@example.com` with password `Local-Pass-123!`, when
`POST /users/sign_in` with that email (also as ` MARIO@Example.com `, with the host's Devise keys) and
password, then `302` to the host's `after_sign_in_path_for`, flash `Signed in successfully.`,
`sign_in_count` 1; with `remember_me=1` the `remember_user_token` cookie is set.

**AUTH-047 Refusal.** When `POST /users/sign_in` with a wrong password, a blank password, an unknown
email, or the right password of a locked user (local or LDAP), and no LDAP server authenticates it,
then `401`, the sign-in form again (HTML, whatever format was asked), flash `Invalid credentials or
password.`, nobody signed in. Same answer for every format since 3.23.0.

**AUTH-048 Malformed form.** When `POST /users/sign_in` comes without a `user` parameter, or with
`user` as a String, then the answer is the wrong-password one (`401`, the form, `Invalid credentials
or password.`), counted by the failed-login limit. Fixed in 3.16.0
([#31](https://github.com/gabrieletassoni/thecore_auth_commons/issues/31)): before it, `500`
(`params[:user][:email]` on a non-Hash).

**AUTH-049 LDAP fallback.** Given the local strategy refused, when the password is not blank, then
every `LdapServer`, `priority` ascending: bind as `admin_user`/`admin_password` (a refused bind:
next server); search `base_dn` for `auth_field` equal to the email as typed (escaped by
`Net::LDAP::Filter.eq`); bind as each found entry's DN with the password; the first entry that binds
wins and the user from `align_user` is signed in (`302`). A blank password never reaches LDAP.

**AUTH-050 Unreachable LDAP server.** Given an `LdapServer` that cannot be reached (127.0.0.1:1),
when a sign-in fails locally and reaches LDAP, then the server is skipped with a warning
(`LDAP server <id> (127.0.0.1:1) unreachable: Errno::ECONNREFUSED: …`; `Net::LDAP::Error` and
`SystemCallError`), the next server is tried (it may sign the user in), and with no other server the
answer is `401`. Fixed in 3.16.0
([#32](https://github.com/gabrieletassoni/thecore_auth_commons/issues/32)): before it, `500` and no
later server tried.

**AUTH-051 LDAP user record.** When LDAP authenticates an email, then `align_user` finds the user by
the email stripped and downcased, in any letter case (AUTH-052), or builds one with a `generate_secure_password` password; sets
`auth_source` to `"ldap <server id>"` (also on an existing local user, whose local password keeps
working); saves with `validate: false`, and a save returning false is only printed
(`Cannot save user …`) while the unsaved user is returned.

**AUTH-052 LDAP email case.** Given `mario@example.com` exists, when LDAP authenticates
` Mario@Example.COM `, then the email is stripped and downcased before LDAP and `align_user`, the
existing user is found and signed in, and no second user is created (sign-in and import alike). The
migration `MergeCaseDuplicateUsers` merges users already stored twice: the oldest stays and gets the
copy's admin flag, roles and every row whose foreign key references the copy, then the copy is
deleted; a copy whose rows a unique index won't move stays, reported, and the migration doesn't fail.
Fixed in 3.16.0 ([#33](https://github.com/gabrieletassoni/thecore_auth_commons/issues/33)): before
it, `Luigi@Example.com` created a second user next to `luigi@example.com`.

**AUTH-053 LDAP field mapping.** Given a server whose `name`, `surname`, `phone`, `code` columns
name LDAP attributes, when `align_user`, then the host's `User#name`, `surname`, `phone`, `code`
(only if the host has them) get the attribute's first value; an attribute missing from the entry
writes `nil` over the stored value; a blank server field leaves the column alone.

**AUTH-054 LDAP groups.** When `align_user`, then for each `memberOf` value the first RDN's value
(`CN=Supervisor,OU=G,DC=x` → `Supervisor`) is a role, found in any letter case or created, and the
roles and admin flag follow the groups as AUTH-095 and AUTH-096 say; a group named `Administrators`,
`Domain Admins`, `Schema Admins`, `Enterprise Admins`, `admins` or `administrators` makes the user
admin. Fixed in 3.16.0 ([#34](https://github.com/gabrieletassoni/thecore_auth_commons/issues/34)):
before it nothing was ever taken away (a user who left every group kept admin and every role).

**AUTH-055 Group name differing in case from a role.** Given a Role `planner`, when an entry has
group `CN=Planner,…`, then `align_user` links the existing `planner` (matched in any letter case) and
creates no Role. Fixed in 3.16.0
([#35](https://github.com/gabrieletassoni/thecore_auth_commons/issues/35)): before it the exact-name
lookup built an invalid Role and the link raised `ActiveRecord::NotNullViolation` (LDAP sign-in `500`).

**AUTH-056 Blank email.** When `align_user` gets a blank email (`""`, spaces, `nil`), then it returns
`nil` and creates no user; a blank email never reaches LDAP at sign-in. Fixed in 3.16.0
([#36](https://github.com/gabrieletassoni/thecore_auth_commons/issues/36)): before it a user with
email `""` was saved (validations skipped).

**AUTH-057 Password rules.** When a `User` is validated, then a password is refused shorter than
`MIN_PASSWORD_LENGTH` (default 8) or longer than 128 (`Password is too short (minimum is 8
characters)`), or, when not blank, without an uppercase letter, a lowercase letter, a digit and
another character (`Password must contain at least one uppercase letter, one lowercase letter, one
number and one special character`; `Abcdef1!` passes); each confirmation error gives one message: a
different confirmation `Confirm Password doesn't match Password`, a missing one on create `Confirm
Password can't be blank`, a password changed on an existing user without confirmation `Password
passwords must match`. Fixed in 3.16.0
([#36](https://github.com/gabrieletassoni/thecore_auth_commons/issues/36)): before it a different or
missing confirmation gave two messages (the second `Password passwords must match`).

**AUTH-058 Email rules.** When a `User` is validated, then the email is required, unique in any case
(`MARIO@example.com` → `has already been taken`, stored lowercased by the host's Devise keys) and
must match `local@domain.tld` with a letters-only TLD of 2 or more: `a@b.co`, `a@b.co.uk`,
`a+b@x.io` pass; `a@b.c`, `a@localhost` are invalid.

**AUTH-059 Session timeout.** Given `SESSION_TIMEOUT_IN_MINUTES` (default 31), when a web session is
idle longer, then Devise's timeoutable ends it (`User.timeout_in` 31 minutes).

**AUTH-060 `User#authenticate`.** When `user.authenticate(password)`, then the user for the right
password, `nil` otherwise (model_driven_api's API login).

**AUTH-061 LDAP logging.** When LDAP is tried, then every log line names a server as
`LDAP server <id> (<host>:<port>)` (`LdapServer#log_name`) and carries neither the admin or user
password nor the email; `LdapServer#inspect` shows `admin_password` as `[FILTERED]`. Fixed in 3.16.0
([#37](https://github.com/gabrieletassoni/thecore_auth_commons/issues/37)): before it the debug log
printed `server.inspect` with `admin_password` in clear, and the email of every attempt.

**AUTH-095 LDAP role links.** When `align_user` links a group's role that the user doesn't have, then
the link records the server (`role_users.ldap_server_id`); when the user is no longer in that group,
that server's link goes. A link made by hand, or one that existed before LDAP saw the group
(`ldap_server_id` empty), is never removed. Removing the server turns its links into hand-made ones.
New in 3.16.0 ([#34](https://github.com/gabrieletassoni/thecore_auth_commons/issues/34), maintainer's
decisions 2026-12-12).

**AUTH-096 LDAP admin.** When `align_user` sees an admin group and the user isn't admin, then the user
becomes admin and `admin_granted_by_ldap` is set; when the user is in no admin group, an admin flag
LDAP gave is taken back, unless the user is the last admin (kept, warning `LDAP: user <id> keeps
admin: it is the last admin`); an admin made by hand (or the first admin) is never taken back. New in
3.16.0 ([#34](https://github.com/gabrieletassoni/thecore_auth_commons/issues/34), maintainer's
decisions 2026-12-12).

## OAuth sign-in

Sign-in through Microsoft Entra ID or Google. `config/initializers/omniauth.rb` (providers, each only
when its env vars are set), `User`'s `:omniauthable` with `omniauth_providers`,
`Users::OmniauthCallbacksController` (`app/controllers/users/omniauth_callbacks_controller.rb`),
`ThecoreAuthCommons.check_user`, `oauth_vars?`, `entra_id_vars?`, `shared_entra_tenant?`, `google_oauth2_vars?`
(`lib/thecore_auth_commons.rb`). The locked-user case is covered by
`test/locked_user_web_login_test.rb`, `check_user` by `test/check_user_test.rb`, the POST-only
request phase by `test/omniauth_request_methods_test.rb` (GitHub #9). Probed in the Dummy app on
PostgreSQL (2026-12-12) through its `test_oauth/google` route with `request.env["omniauth.auth"]`
stubbed; the provider strategies are read only (omniauth-entra-id 3.1.1, omniauth-google-oauth2).
No Labs backend has OAuth configured and none has an OAuth user (2026-12-12); customer
installations not checked.

Callers outside this gem:
- thecore_ui_commons `config/routes.rb`: `omniauth_callbacks: "users/omniauth_callbacks"` in
  `devise_for :users` only when `oauth_vars?`;
- model_driven_api `Api::V2::Auth::OauthController` (API OAuth: `check_user(info.email, …)`) and its
  routes, drawn only when `oauth_vars?`;
- Devise's `devise/shared/_links` "Sign in with …" (`button_to`, a POST with the CSRF token);
  omniauth-rails_csrf_protection comes from thecore_ui_commons;
- `LoginFailureThrottle` (this gem) counts failed callbacks on `/users/auth/:provider/callback`.

| id | risk | status | test |
| --- | --- | --- | --- |
| AUTH-062 | host contract | confirmed | `test/oauth_providers_test.rb` |
| AUTH-063 | security | confirmed | `test/omniauth_request_methods_test.rb` |
| AUTH-064 | security | confirmed | `test/oauth_sign_in_test.rb`, `test/check_user_test.rb` |
| AUTH-065 | security | confirmed | `test/oauth_sign_in_test.rb`, `test/check_user_test.rb` |
| AUTH-066 | host contract | confirmed | `test/oauth_sign_in_test.rb` |
| AUTH-067 | other | confirmed | `test/oauth_sign_in_test.rb` |
| AUTH-068 | security | confirmed | `test/oauth_sign_in_test.rb` |
| AUTH-069 | security | confirmed | `test/oauth_sign_in_test.rb` |
| AUTH-070 | security | confirmed | `test/oauth_identity_test.rb` |
| AUTH-071 | security | confirmed | `test/oauth_sign_in_test.rb` |
| AUTH-099 | host contract | confirmed | `test/oauth_providers_test.rb` |
| AUTH-100 | host contract | confirmed | `test/entra_single_tenant_test.rb` |

**AUTH-062 Providers from the environment.** Given `ENTRA_CLIENT_ID`, `ENTRA_CLIENT_SECRET` and
`ENTRA_TENANT_ID` all present, on a single tenant (AUTH-100), then the `entra_id` strategy is registered as `microsoft` (scope
`openid profile email User.Read`, prompt `select_account`, the tenant's endpoints); given `GOOGLE_CLIENT_ID` and
`GOOGLE_CLIENT_SECRET`, the `google_oauth2` strategy as `google` (scope `email,profile`, prompt
`select_account`, access `online`). With neither, `User.omniauth_providers` is `[]`,
`oauth_vars?` is false and no callback route exists. The env is read at boot.

**AUTH-099 Provider settings for another stack.** `ThecoreAuthCommons.oauth_providers` answers
`{ name => { strategy:, options: } }` for the providers AUTH-062 registers, and nothing for a provider
whose variables are missing: model_driven_api registers the same providers for its non-User subjects.

**AUTH-100 Entra ID on a single tenant.** Given `ENTRA_TENANT_ID` is `common`, `organizations`,
`consumers` or the id of `consumers` (`SHARED_ENTRA_TENANTS`; blanks around it and letter case ignored),
then Entra ID is off as if its variables were missing (AUTH-062, AUTH-099): `entra_id_vars?` is false, no
`microsoft` in `User.omniauth_providers` nor in `oauth_providers`, no callback route, the start redirects
nowhere, and a warning in the log at boot says why. Google, if configured, stays. Any other tenant, by id or
by domain, works as AUTH-062 says.

**AUTH-063 Request phase.** When the browser starts a provider sign-in at `/users/auth/:provider`,
then only a POST with the session's authenticity token redirects to the provider; a GET doesn't
start it, a POST without the token is refused, and GET is not silenced in `allowed_request_methods`.

**AUTH-064 Callback, new user.** Given the provider answers an email (Google: only a verified one;
Entra ID: its `email` claim), when the callback runs, then `check_user` strips and downcases it
(` Stranger@Gmail.COM ` is the same user as `stranger@gmail.com`) and, when no user has it, creates
one with a `generate_secure_password` password, `auth_source` `google` or `entra_id`, no admin and
no role; every other scope is signed out, the user is signed in, `302` to the host's
`after_sign_in_path_for`, flash `Successfully authenticated from Google account.` Only for a domain of `OAUTH_ALLOWED_DOMAINS` (AUTH-071).

**AUTH-065 Callback, existing user.** Given a user with that email, when the callback runs, then only
the host's `name`/`surname` change (when the host has them); password, `admin` and `auth_source`
(`local` for a local user) stay; an admin stays admin and is signed in.

**AUTH-066 Name and surname keys.** When the callback reads the provider's info, then name is
`given_name`, else `first_name`, else `name`; surname is `family_name`, else `last_name`, else
`surname`.

**AUTH-067 Refusal.** Given a blank or missing email, or one the `User` validations refuse
(`not-an-email`), when the callback runs, then nobody is signed in, `302` to the sign-in form, flash
`Your Google account can't sign in here.` (Italian `Il tuo account Google non può accedere qui.`):
the email is never shown. Fixed in 3.16.0
([#41](https://github.com/gabrieletassoni/thecore_auth_commons/issues/41)): before it the flash showed
the email with an English reason in every locale.

**AUTH-068 Locked user.** Given a locked user, when the callback authenticates them, then `302` to the
sign-in form, flash `Invalid credentials or password.`, nobody signed in.

**AUTH-069 Logging.** When the callback runs, then the info log says only the provider and the
outcome (`OAuth Google: signed in`, `OAuth Google: refused`): no email, name or provider info.
Fixed in 3.16.0 ([#41](https://github.com/gabrieletassoni/thecore_auth_commons/issues/41)): before
it the log printed `auth.info` and the uid, email, name and surname.

**AUTH-070 OAuth identity.** When a Google or Entra ID callback brings the provider's own id (`uid`:
Google `sub`, Entra ID tenant + object id), then the user linked to that provider and id signs in,
whatever email the provider sends now; with no such user, the user with that email (any letter case)
is linked (`users.oauth_provider`, `users.oauth_uid`, unique together) and signs in, unless it is
already linked to another id of the same provider (refused like AUTH-067); a user OAuth creates
(AUTH-071) is linked at once. `ENTRA_TENANT_ID` is the customer's single tenant
(AUTH-100). `check_user` without `uid:` (model_driven_api's API callback until its #13) matches by
email only. Fixed in 3.16.0 ([#40](https://github.com/gabrieletassoni/thecore_auth_commons/issues/40),
maintainer's decisions 2026-12-12: Google too): before it the user was matched by the email claim
only.

**AUTH-071 Who OAuth creates.** When a Google or Entra ID callback brings an email no user has, then
a user is created only when its domain is in `OAUTH_ALLOWED_DOMAINS` (comma-separated, any letter
case, read at each sign-in: ` Company.com , partner.it` lets `new@company.COM` in); with the
variable unset or blank nobody is created; any other email is refused like AUTH-067. An existing user
signs in whatever the domain. Applies to model_driven_api's API callback too (`check_user`). Fixed in
3.16.0 ([#39](https://github.com/gabrieletassoni/thecore_auth_commons/issues/39)): before it any
account of any domain got a user and a session.

## LDAP servers

The `LdapServer` model (`app/models/ldap_server.rb`, table `ldap_servers`) and its API concern
`Api::LdapServer` (`app/models/concerns/api/ldap_server.rb`, `json_attrs`); its RailsAdmin
configuration moved to thecore_ui_rails_admin in 3.16.0 (#45, ADR 0014 kind A: AUTH-080 deleted, the
id is not reused); the connection options
every LDAP caller builds from it (`Ldap::Authenticator`, `import_ldap_users_task`,
`test_connection`). How a server is used to sign in is in [Local and LDAP sign-in](#local-and-ldap-sign-in).
Probed in the Dummy app on PostgreSQL (2026-12-12); net-ldap 0.21.0 read. Labs (2026-12-12): one
server only, on myapp3dev-acme (no SSL, 6 LDAP users); none elsewhere.

Callers outside this gem:
- thecore_ui_rails_admin `test_ldap_server` member action (`LdapServer.find`, `test_connection`,
  `Ldap::Authenticator#auth_on_single_server`) and the RailsAdmin CRUD;
- model_driven_api CRUD (`/api/v2/ldap_servers`, v3): `write_only_attributes` read by its
  serializers (`Api::ResourceAttributeSet`, `request_json_attrs`), `ransackable_attributes` for v3
  filters.

| id | risk | status | test |
| --- | --- | --- | --- |
| AUTH-072 | data integrity | confirmed | `test/ldap_server_fields_test.rb` |
| AUTH-073 | external integrations | confirmed | `test/ldap_server_fields_test.rb` |
| AUTH-074 | security | confirmed | `test/ldap_server_admin_password_test.rb` |
| AUTH-075 | host contract | confirmed | `test/ldap_server_json_attrs_test.rb` |
| AUTH-076 | external integrations | confirmed | `test/ldap_server_test_connection_test.rb` |
| AUTH-077 | data integrity | confirmed | `test/ldap_server_removal_test.rb` |
| AUTH-078 | security | confirmed | `test/ldap_transport_test.rb` |
| AUTH-079 | security | confirmed | `test/ldap_server_encryption_test.rb` |

**AUTH-072 Fields.** When an `LdapServer` is validated, then `host` and `base_dn` are required
(`Host can't be blank`, `Base DN can't be blank`), the port is an integer from 1 to 65535, the
priority an integer, the auth field present, and no other server has the same host (any letter case)
and base DN; a new one defaults to port `389`, priority `1`, `use_ssl` false, `auth_field`
`userPrincipalName`. Fixed in 3.16.0
([#44](https://github.com/gabrieletassoni/thecore_auth_commons/issues/44)): before it port `-5`,
priority `nil`, a blank auth field (searched as `(=email)`) and a duplicate server were valid.

**AUTH-073 Order.** When servers are listed (`LdapServer.all`, every LDAP caller), then by `priority`
ascending, then by id. Fixed in 3.16.0
([#44](https://github.com/gabrieletassoni/thecore_auth_commons/issues/44)): before it servers with
the same priority came in no fixed order.

**AUTH-074 Write-only admin password.** When an `LdapServer` is serialized (`serializable_hash`,
`as_json`, any `only`/`except`/`methods`), then `admin_password` is never in it; it is in
`LdapServer.write_only_attributes`, not in `ransackable_attributes`, and has no index. JSON keys:
`admin_user auth_field base_dn ca_certificate code created_at host id name phone port priority
surname transport updated_at use_ssl` (`transport` and `ca_certificate` since 3.16.0, AUTH-078).

**AUTH-075 `json_attrs`.** When the model loads without model_driven_api, then
`LdapServer.json_attrs` is `{}` (a host or gem may set it).

**AUTH-076 `test_connection`.** When `server.test_connection`, then a `ConnectionResult`: blank admin
user or password → failure with `ldap_server.test_connection.no_admin_credentials`, without
contacting the server; a bind that works → success; a refused bind → failure with the server's
reason; an unresolvable or refusing host → failure with the error's message; it never raises.

**AUTH-077 Removal.** When an `LdapServer` is destroyed, then every user with `auth_source`
`"ldap <its id>"` becomes `"local"` (record and roles kept, its LDAP links turned hand-made, AUTH-095; signing in again needs a local password
set by hand); users of other servers are untouched.

**AUTH-078 Transport.** When any LDAP caller connects (sign-in, import, `test_connection`, all through
`LdapServer#ldap`), then the server's `transport` decides: `plain` (in clear), `ldaps_unverified`
(any certificate), `ldaps_customer_ca` (only certificates the customer's CA signed, its PEM in
`ca_certificate`, for the server's host name), `ldaps_system_ca` (OpenSSL's default CAs and host-name
check); a refused certificate is a failed bind for that server (`certificate verify failed`, the
next server is tried, `test_connection` says why). `ldaps_customer_ca` requires a PEM certificate;
any other transport name is invalid. `use_ssl` mirrors the transport (true for LDAPS); a client that
sets only `use_ssl` gets its old meaning (true → `ldaps_unverified`, false → `plain`), and the
migration gives existing servers the same. Fixed in 3.16.0
([#43](https://github.com/gabrieletassoni/thecore_auth_commons/issues/43)): before it `use_ssl`
meant LDAPS without certificate verification and nothing else could be chosen.

**AUTH-079 Stored admin password.** When an admin password is saved, then `ldap_servers.admin_password`
holds it encrypted (Active Record Encryption, non-deterministic), with the host's Active Record
encryption keys when it has them, else with a key derived from `SECRET_KEY_BASE` alone for this
attribute (PBKDF2-SHA256, 1000 iterations, not the app's key generator: since 3.16.2; every Labs
host, 2026-12-12); reading it gives the clear text back. A password stored in clear
before 3.16.0 is still read, and the migration `EncryptLdapServerAdminPasswords` encrypts it. A
password encrypted with another key (`SECRET_KEY_BASE` changed) is never raised:
`admin_password_unreadable?` is true, `test_connection` fails with `The stored admin password can't be
read (has SECRET_KEY_BASE changed?): type it again`, sign-in and import skip the server with a
warning. Fixed in 3.16.0 ([#46](https://github.com/gabrieletassoni/thecore_auth_commons/issues/46),
brought forward from release/4 by the maintainer): before it the password was stored in clear.

## LDAP user import

Bulk creation and update of users from every LDAP server. `ThecoreAuthCommons.import_ldap_users_task`
(`lib/thecore_auth_commons.rb`), run by the rake task `ldap:sync_users` (`lib/tasks/ldap.rake`)
and by `BackgroundLdapImportJob` (`app/jobs/background_ldap_import_job.rb`); each entry goes
through `align_user`, whose behaviour is in [Local and LDAP sign-in](#local-and-ldap-sign-in)
(AUTH-051..056: the fixes there, #33 #34 #35 #36, apply to the import too). Probed in the Dummy app
on PostgreSQL (2026-12-12) with `Net::LDAP#bind`/`#search` stubbed and a real unreachable server.

Callers outside this gem: none. No release/3 host or ATOM enqueues `BackgroundLdapImportJob`,
schedules it (no `cron_for_*` setting, no recurring task) or calls the task; thecore_ui_rails_admin's
unregistered `import_users_from_ldap` action was deleted (its #35). The import runs only when
someone types `rails ldap:sync_users` (or enqueues the job by hand).

| id | risk | status | test |
| --- | --- | --- | --- |
| AUTH-081 | host contract | confirmed | `test/ldap_import_entry_points_test.rb` |
| AUTH-082 | external integrations | confirmed | `test/ldap_import_test.rb` |
| AUTH-083 | external integrations | confirmed | `test/ldap_import_test.rb` |
| AUTH-084 | security | confirmed | `test/ldap_import_locking_test.rb` |
| AUTH-085 | security | confirmed | `test/ldap_import_test.rb` |
| AUTH-086 | external integrations | confirmed | `test/ldap_import_test.rb` |

**AUTH-081 Entry points.** When `rails ldap:sync_users` runs or `BackgroundLdapImportJob` performs,
then `import_ldap_users_task` runs; the job goes on `ThecoreBackgroundJobs.queue_name(:default)`
(`<COMPOSE_PROJECT_NAME>_default`, `notset_default` when unset). The seeds create the Setting
`schedules.cron_for_background_ldap_import_job` blank (off): a cron expression there makes
thecore_background_jobs schedule the job; thecore_ui_rails_admin adds an action to enqueue it now
(its #42). Fixed in 3.16.0 ([#48](https://github.com/gabrieletassoni/thecore_auth_commons/issues/48)):
before it nothing enqueued or scheduled the job.

**AUTH-082 Import.** When the import runs (`Ldap::Importer`), then for each server by priority, then
id: bind as admin; search `base_dn` with `(<auth_field>=*)` (`(mail=*)`); for each entry the email
is the first value of `auth_field`, stripped and downcased (a blank one is skipped), and goes to
`align_user` (AUTH-051..056, AUTH-095, AUTH-096). It returns the number of users saved and prints
`== LDAP user import: <n> servers ==`, one line per server with its counts (AUTH-085) and `== Done:
<n> users imported ==`. Since 3.16.0 the output carries no email and counts only saved users
(#49); before it the lines were Italian, one per email, and counted every entry handed to
`align_user`.

**AUTH-083 Failing server.** Given a server that cannot be reached (or refuses the admin bind, or
fails TLS), when the import reaches it, then it prints `LDAP server <id> (<host>:<port>) failed:
<reason>` and goes on with the next server; the run raises
`ThecoreAuthCommons::LdapImportFailed` (`every LDAP server failed`, the job ends in error) only when
every server failed. Fixed in 3.16.0
([#49](https://github.com/gabrieletassoni/thecore_auth_commons/issues/49)): before it
`Errno::ECONNREFUSED` stopped the whole import.

**AUTH-084 Users who left LDAP.** When a server's import search completes, then its users
(`auth_source "ldap <id>"`) the search didn't return, and those whose AD account is disabled
(`userAccountControl` bit 0x2), are locked and marked `locked_by_ldap`; a disabled account that was
never imported is not created; a user the import locked who comes back enabled is unlocked; a lock
set by hand (`locked_by_ldap` false), local users and other servers' users are never touched; the
last unlocked admin is never locked (`user <id> not locked: it is the last unlocked admin`); an
incomplete search locks nobody (AUTH-086). The server's line counts `locked` and `unlocked`. Fixed in
3.16.0 ([#50](https://github.com/gabrieletassoni/thecore_auth_commons/issues/50), maintainer's
decisions 2026-12-12): before it users who left the directory kept their access.

**AUTH-085 Output.** When the import runs, then it prints a start line with the number of servers,
one line per server with its counts (`LDAP server <id> (<host>:<port>): 2 imported, 0 not saved, 1
skipped`; more counts in AUTH-084), and `== Done: <n> users imported ==`: no email. Fixed in 3.16.0
([#49](https://github.com/gabrieletassoni/thecore_auth_commons/issues/49)): before it every imported
email was printed, in Italian lines.

**AUTH-086 Large directories.** When the import searches a server, then net-ldap pages the search
itself when the server advertises paged results (Active Directory does); a search that ends
incomplete (size limit, any non-success result code) is a failure for that server (`LDAP server <id>
(<host>:<port>) failed: search incomplete (4 Size Limit Exceeded)`), never a complete import, and
never locks anyone (AUTH-084). Fixed in 3.16.0
([#51](https://github.com/gabrieletassoni/thecore_auth_commons/issues/51)): before it the search's
result code was ignored and a truncated import reported success.

## Failed-login limit

`ThecoreAuthCommons::LoginFailureThrottle` (`lib/thecore_auth_commons/login_failure_throttle.rb`),
a Rack middleware the engine inserts right after `ActionDispatch::RemoteIp`
(`lib/thecore_auth_commons/engine.rb`; private ticket 6052, release/3 part of host ADR 0040 point 5;
counters in memory from GitHub #11 to 3.18.0, in PostgreSQL since #58, thecore ADR 0017). Covered by
`test/login_failure_throttle_test.rb`, `test/login_failure_throttle_paths_test.rb`,
`test/login_failure_throttle_devices_test.rb` and
`test/login_failure_throttle_shared_counter_test.rb`. Read and checked against those
tests (2026-12-12); Labs: every backend runs with `RAILS_RELATIVE_URL_ROOT` `/`, no
`THECORE_LOGIN_FAILURES_PER_MINUTE` and Rails' default trusted proxies.

Callers outside this gem: the routes it watches come from thecore_ui_commons (`devise_for :users`,
scoped under `RAILS_RELATIVE_URL_ROOT`) and model_driven_api (`POST /api/v2|v3/authenticate`, and,
when OAuth is configured, `/auth/:provider/callback` and `/api/v2/auth/:provider/callback`, and, with
device login, `POST /api/v2|v3/auth/device/registration|challenge|session`, its ADR 0010);
model_driven_api's API login answers 401 on a refusal, which this counts.

| id | risk | status | test |
| --- | --- | --- | --- |
| AUTH-087 | security | confirmed | `test/login_failure_throttle_test.rb`, `test/login_failure_throttle_paths_test.rb` |
| AUTH-088 | security | confirmed | `test/login_failure_throttle_test.rb`, `test/login_failure_throttle_paths_test.rb` |
| AUTH-089 | security | confirmed | `test/login_failure_throttle_test.rb` |
| AUTH-090 | host contract | confirmed | `test/login_failure_throttle_shared_counter_test.rb`, `test/login_failure_throttle_test.rb` |
| AUTH-091 | security | confirmed | `test/login_failure_throttle_paths_test.rb` |
| AUTH-092 | other | confirmed | `test/login_failure_throttle_paths_test.rb` |
| AUTH-101 | security | confirmed | `test/login_failure_throttle_devices_test.rb` |
| AUTH-102 | host contract | confirmed | `test/login_failure_throttle_devices_test.rb` |

**AUTH-087 What counts.** When a request is `POST /users/sign_in`, `POST /api/v<N>/authenticate`
(however the router accepts the path, AUTH-091) or any method on `/users/auth/<provider>/callback`, then a
`401` answer counts as one failure for the client's IP, and so does an OAuth callback with
`omniauth.error`/`omniauth.error.type` set or a 3xx to a path ending in `/users/sign_in`. Nothing
else counts: successes, other statuses (a `500` included), other routes (the sign-in form's GET too).
The Registered devices' endpoints are in AUTH-101.

**AUTH-088 Limit and answer.** Given `THECORE_LOGIN_FAILURES_PER_MINUTE` (default `20`; `0` turns it
off; a negative or non-numeric value means `20`), when an IP has that many failures in the current
clock minute, then every watched request from it (the right password too) answers `429` with
`Retry-After` (seconds to the end of the minute), body
`{"error":"Too many failed login attempts: retry in N seconds."}` under `/api/`, the same sentence
as plain text elsewhere (translated, AUTH-092), and a warning log line with the IP; the next minute starts from zero;
other IPs are not affected.

**AUTH-089 Client IP.** When the IP is taken, then it is the connection's peer, unless the peer is a
trusted proxy (`config.action_dispatch.trusted_proxies`, Rails' private ranges by default): only
then `request.remote_ip` from X-Forwarded-For. A forged X-Forwarded-For sent from an untrusted
address does not get a fresh count.

**AUTH-090 Counters.** Then the failures are counted in the app's own PostgreSQL (table
`login_failure_counts`, one row per client IP and clock minute), so the limit holds on the sum of the
failures of every process using that database, whatever the number of Puma workers, and concurrent
failures are never lost. The count is read before the login and written after a failure, with no
lock and no database connection held in between: requests already in flight when the limit is
reached may still get through. A restart keeps the current minute's count; the first failure of an IP
in a minute deletes the rows older than the previous minute. When the table can't be read or written (database
down, migration not run yet) the login gets its own answer, each process counts in its own memory
until the table is back (then the two counts add up), and one warning per minute and process is logged. With the limit at `0` the
table is neither read nor written. Redis is never used (`REDIS_URL`,
`THECORE_LOGIN_THROTTLE_REDIS_URL` ignored). In the test environment nothing is counted unless a test
sets `LoginFailureThrottle.store`. Rewritten for
[#58](https://github.com/gabrieletassoni/thecore_auth_commons/issues/58): until 3.18.0 each process
had its own count in memory, so N workers allowed up to N times the limit (maintainer's confirmation
2026-12-22).

**AUTH-091 Paths watched.** Then the watched paths are matched after the `RAILS_RELATIVE_URL_ROOT`
prefix the routes are drawn under (`/myapp/users/sign_in` with `/myapp/`), and they include
model_driven_api's OAuth callbacks (`/auth/<provider>/callback`, `/api/v<N>/auth/<provider>/callback`)
next to the web ones. The path is read as Rails' router reads it (`Journey::Router::Utils.normalize_path`)
and with any format suffix (since 3.23.0); a path that only starts like a login is not watched. Fixed in 3.16.0
([#53](https://github.com/gabrieletassoni/thecore_auth_commons/issues/53)): before it those were never
counted nor limited.

**AUTH-092 Language.** When the limit answers, then the message is in the first language of the
request's `Accept-Language` the app has, else the default one: `Troppi accessi falliti: riprova tra 55
secondi.` (`it`), `Too many failed login attempts: retry in 55 seconds.` (`en`, and for `de`); under
`/api/` inside `{"error": …}`. Fixed in 3.16.0
([#53](https://github.com/gabrieletassoni/thecore_auth_commons/issues/53)): before it the message was
English in every locale.

**AUTH-101 Registered devices.** Given `THECORE_DEVICE_LOGIN=enabled` (model_driven_api), when a `POST` to
`/api/v<N>/auth/device/registration`, `challenge` or `session` (after `RAILS_RELATIVE_URL_ROOT`, as AUTH-091)
answers `401` (`registration_code_invalid`, `device_key_unknown`, `device_challenge_invalid`), then it
counts with the other failed logins of that IP, and over the limit the three endpoints answer the `429` of
AUTH-088, the good calls too. Never counted: successes, so many terminals behind one address are not
limited; `403` (`device_revoked` and `device_user_refused`, told only to who has proved the code or the key:
a revoked terminal that keeps trying does not lock its office out; an Origin not in the list); `422`
(`public_key_invalid`, answered before the code is tried) and `400`. New in
[#64](https://github.com/gabrieletassoni/thecore_auth_commons/issues/64).

**AUTH-102 No device login.** Given `THECORE_DEVICE_LOGIN` unset, blank or any other value, when a request
goes to those paths, then it is neither counted nor limited: they are any other path of the API, which
answers `401` to who has no session. The same holds, with device login too, for any other method or path
under `auth/device/`.

## Routes before Warden

`ThecoreAuthCommons::LoadRoutesBeforeWarden` (`lib/thecore_auth_commons/load_routes_before_warden.rb`),
a Rack middleware the engine inserts right before Devise's `Warden::Manager`
(`lib/thecore_auth_commons/engine.rb`; private ticket 6329, 3.8.2). With `config.eager_load` off
(development, tests outside CI) Rails 8 draws the routes on the first request, inside the router;
Devise registers Warden's strategies only when the routes load, but Warden copies its config when
the request enters `Warden::Manager`, before the router. Covered by
`test/load_routes_before_warden_test.rb` (not id-named); the cold sign-in end to end by the MyApp
ACME host's `test/integration/first_request_sign_in_test.rb` (a fresh process). Read (2026-12-12).

Callers outside this gem: none (the engine inserts it); every host relies on it in development.

| id | risk | status | test |
| --- | --- | --- | --- |
| AUTH-093 | host contract | confirmed | `test/load_routes_before_warden_test.rb` |
| AUTH-094 | security | confirmed | `test/load_routes_before_warden_test.rb` |

**AUTH-093 Position.** When the app boots, then the middleware sits immediately before
`Warden::Manager` in the stack.

**AUTH-094 First request of a process.** Given `config.eager_load` off and no request served yet,
when the first request is a sign-in with the right password (or carries an open session), then the
routes are loaded before Warden sees it, so the sign-in succeeds (and the session is recognised);
after that, and always with `eager_load` on, it does nothing more than
`reload_routes_unless_loaded`, which returns at once.

## Final abilities

`FinalAbilities` (`config/initializers/final_abilities.rb`, an empty module) and the last step of
`ThecoreAuthCommonsCanCanCanConcern#initialize` (`config/initializers/concern_cancancan.rb`). New
behaviour ([#21](https://github.com/gabrieletassoni/thecore_auth_commons/issues/21)) for [thecore_ui_rails_admin#36](https://github.com/gabrieletassoni/thecore_ui_rails_admin/issues/36)
(thecore ADR 0014 kind B): a gem defines there the rules no database role permission may lift;
thecore_ui_rails_admin defines `FinalAbilities::ThecoreUiRailsAdmin`.

| id | given / when / then | risk | status | test |
| --- | --- | --- | --- | --- |
| AUTH-029 | given a user whose role has the permission `can manage all` and a class `FinalAbilities::X` that says `cannot :destroy, Role`, when `Ability.new(user)`, then `cannot?(:destroy, Role)` and still `can?(:update, Role)`: `FinalAbilities::*` classes are merged after the role permissions, in name order; the same rule in an `Abilities::*` class is lifted by the role (`can?(:destroy, Role)`), as before | security | confirmed | `test/final_abilities_test.rb` |

## Seeds and first admin

What a host gets on `thecore:db:seed`: `Thecore::Seed.save_setting` / `delete_setting`
(`lib/thecore/seed.rb`), the helpers every Thecore ATOM's and host's `db/seeds.rb` calls;
`ThecoreAuthCommons.seed_first_admin` and `generate_secure_password` (`lib/thecore_auth_commons.rb`);
this gem's `db/seeds.rb` (first admin, then the `Predicate` / `Action` / `Target` vocabularies);
the `thecore:db:seed|init|update|reset` rake tasks (`lib/tasks/thecore_auth_commons_tasks.rake`).
Internal: the `Zeitwerk::Loader.eager_load_all` and the `fill` helper of `db/seeds.rb`.
Probed in the Dummy app on PostgreSQL with thecore_settings 3.7.0 (2026-12-11).

Callers outside this ATOM (2026-12-11):
- `save_setting`, from the `db/seeds.rb` of thecore_backend_commons (`main.app_name`, every
  `smtp.*` key with `""`, `vapid.*` keys including the generated `private_key`,
  `action_cable.broadcast_record_changes`), thecore_ui_rails_admin
  (`main.after_sign_in_redirect_to_root_action`, `""`), thecore_ui_commons, thecore-example-overrides
  (`main.models_in_dashboard`, nil), thecore_example_items_common, thecore-example-items-importer,
  thecore-example-locations-common, thecore_dataentry_commons, thecore-tracker-models,
  thecore-tracker-tracks (`track.rfid_debug`, `false`), myshop_models (`smtp.user_name` /
  `password`, nil), myshop-charts, mysensor, mystore, odoo_connector, corporate-printers; from the
  hosts' `db/seeds.rb` (myapp: `myapp.use_time`, `true`, read back by myapp's
  `use_time_enabled?` as `raw == "true"`; `pdf_share.password`; myfleet, mystore-bancolini,
  -default, -initech (`gaweb.password`, `""`), -acme, myshop-default) and from a mysensor integration
  test. Hosts rely on its overwrite rule: myapp's, myshop's and myshop-globex's
  `lib/default_schedules.rb` avoid it because it fills a blank Setting (AUTH-016), and
  myshop-globex's `lib/oracle_settings.rb` because it printed the value until 3.14.0.
- `delete_setting`, from the seeds of corporate-printers and myshop_models.
- `seed_first_admin` and `generate_secure_password`: no caller outside this ATOM (the latter is
  also used by `check_user` and `align_user`, OAuth and LDAP seams).
- The rake tasks: the installer entrypoints (`db:migrate` then `thecore:db:seed` on every start)
  and model_driven_api, which appends `thecore:db:raw_grants_after_seed` to `thecore:db:seed`.

| id | risk | status | test |
| --- | --- | --- | --- |
| AUTH-012 | host contract | confirmed | `test/seed_test.rb` |
| AUTH-013 | host contract | confirmed | `test/seed_test.rb`, `test/seeded_booleans_migration_test.rb` |
| AUTH-014 | host contract | confirmed | `test/seed_test.rb` |
| AUTH-015 | host contract | confirmed | `test/seed_test.rb` |
| AUTH-016 | host contract | confirmed | `test/seed_test.rb` |
| AUTH-017 | security | confirmed | `test/seed_test.rb` |
| AUTH-018 | data integrity | confirmed | `test/seed_test.rb` |
| AUTH-019 | host contract | confirmed | `test/seed_test.rb` |
| AUTH-020 | security | confirmed | `test/seed_first_admin_test.rb` |
| AUTH-021 | security | confirmed | `test/seed_first_admin_test.rb` |
| AUTH-022 | security | confirmed | `test/seed_first_admin_test.rb` |
| AUTH-023 | security | confirmed | `test/seed_first_admin_test.rb` |
| AUTH-024 | security | confirmed | `test/seed_first_admin_test.rb` |
| AUTH-025 | security | confirmed | `test/seed_first_admin_test.rb` |
| AUTH-026 | security | confirmed | `test/seed_vocabularies_test.rb` |
| AUTH-027 | data integrity | confirmed | `test/seed_vocabularies_test.rb` |
| AUTH-028 | host contract | confirmed | `test/thecore_db_tasks_test.rb` |

**AUTH-012 A seed value fills a missing key.** Given no row for `p`.`str`, when
`Thecore::Seed.save_setting(:p, :str, "x")` (ns and key as symbols or strings), then one row
`ns: "p", key: "str", raw: "x", kind: "string"`; values are stored as their string (`30` as `"30"`,
`-75` as `"-75"`).

**AUTH-013 A seeded boolean is stored as `"true"` / `"false"`.** Given no row for `p`.`truev`, when
`save_setting(:p, :truev, true)`, then the row's `raw` is `"true"` (`false` gives `"false"`); the
migration `ConvertSeededBooleans` turns existing rows holding exactly `"t"` or `"f"` into
`"true"` or `"false"` and leaves `"tf"`, `"T"` and `""` alone. Fixed in 3.14.0 ([#16](https://github.com/gabrieletassoni/thecore_auth_commons/issues/16)):
before it, `true` was stored as `"t"` (Active Record's cast to a string column).

**AUTH-014 A blank seed value writes a blank row.** Given no row for the key, when `save_setting`
with `nil`, `""` or `"  "`, then a row with `raw: ""` is written and `Settings.ns(ns)[key]` reads
`""`; `false` is not blank and is stored as `"false"`. Fixed in 3.14.0 ([#15](https://github.com/gabrieletassoni/thecore_auth_commons/issues/15)): before it,
with thecore_settings >= 3.7.0, no row was written, and `false` was treated as blank.

**AUTH-015 A seed never overwrites a value.** Given a row with `raw: "a"`, when `save_setting`
with `"b"` or with `nil`, then `raw` stays `"a"`.

**AUTH-016 A seed fills a blank row.** Given a row with `raw: ""`, when `save_setting` with `"y"`,
then `raw` becomes `"y"`.

**AUTH-017 The seed log never shows the value.** When `save_setting(ns, key, value)`, then stdout
gets `Seed setting <ns>: <key> written` or `Seed setting <ns>: <key> kept`
(`Seed setting p: secret written`), never the value; `written` only when a row is created or a
blank one gets a value (a blank key seeded blank again is `kept`, 3.14.1). Fixed in 3.14.0 ([#17](https://github.com/gabrieletassoni/thecore_auth_commons/issues/17)): before it,
every call printed `Saving setting if nil <ns>: <key> = <value>` with the value in clear.

**AUTH-018 A key deleted in the same process is seeded again.** Given `save_setting(:q, :one, "1")`,
then `delete_setting(:q, :one)`, when `save_setting(:q, :one, "2")`, then the row holds `"2"` and
`Settings.ns(:q)[:one]` reads `"2"`: `save_setting` reads the row, not the cached namespace, and
unloads the cache after a write. Fixed in 3.14.0 ([#18](https://github.com/gabrieletassoni/thecore_auth_commons/issues/18)): before it, the cached namespace
still answered `"1"` and nothing was written.

**AUTH-019 `delete_setting` removes a key.** Given a row for `p`.`str`, when
`Thecore::Seed.delete_setting(:p, :str)` (symbols or strings), then every row with that ns and key
is destroyed and stdout gets `Removing setting p: str`; a missing key returns `[]`, no error.

**AUTH-020 First admin with a generated password.** Given no user with `admin: true`,
`ADMIN_PASSWORD` unset or `""` and `BASE_DOMAIN=seed.example.com` (unset or `""`: `example.com`),
when `seed_first_admin(storage_dir:)`, then `admin@seed.example.com` is saved with `admin: true`
and a 20-character generated password written to `<storage_dir>/admin_initial_password` (mode
`0600`, created with `File::EXCL`); stdout names the email and the file, never the password; two
installations get different passwords.

**AUTH-021 First admin with `ADMIN_PASSWORD`.** Given no admin and `ADMIN_PASSWORD=Given#Pass1`,
when `seed_first_admin`, then the admin's password is `Given#Pass1`, no file is written and stdout
never shows it; the value is used as given (`short` is accepted: the save skips validations).

**AUTH-022 An existing admin is left alone.** Given any user with `admin: true`, when
`seed_first_admin`, then no user changes and no file is written.

**AUTH-023 An existing password file is never overwritten.** Given no admin and
`<storage_dir>/admin_initial_password` containing `kept`, when `seed_first_admin` without
`ADMIN_PASSWORD`, then the file still holds `kept`, no admin is created and stdout says
`Admin admin@<domain> NON creato: <file> esiste già. Cancellalo e rilancia il seed.`

**AUTH-024 A failed save leaves no password file.** Given no admin and a save that raises, when
`seed_first_admin`, then the error is raised again and no password file remains, so the next seed
retries.

**AUTH-025 A user holding the admin email is left alone.** Given no admin and a non-admin user
`admin@ex.test` with password `Pre#Pass12`, when `seed_first_admin` with `BASE_DOMAIN=ex.test`,
then that user stays non-admin with `Pre#Pass12`, no admin is created, no password file is written
and stdout says `Admin admin@ex.test NON creato: esiste già un utente non admin con questa email.`
Fixed in 3.14.0 ([#19](https://github.com/gabrieletassoni/thecore_auth_commons/issues/19)): before it, that user was made admin and their password replaced.

**AUTH-026 Generated passwords meet the policy.** When `generate_secure_password(length)`, then a
string of `length` characters (default 20) from `a-z A-Z 0-9 ! @ # $ % & * ? - _ + =` with at
least one lowercase, one uppercase, one digit and one symbol, drawn from `SecureRandom`; a length
below 4 raises `ArgumentError` `Length must be at least 4`.

**AUTH-027 Vocabularies are seeded once.** When this gem's `db/seeds.rb` runs, then `Predicate`
holds `can`, `cannot`; `Action` `manage`, `create`, `read`, `update`, `destroy`; `Target` `all`
plus every `ApplicationRecord` subclass underscored (Dummy: `role_user`, `role`,
`permission_role`, `permission`, `otp_challenge`, `ldap_server`, `user`, `target`, `action`,
`predicate`); a second run adds no row (2, 5, 11).

**AUTH-028 `thecore:db:*` tasks.** When `thecore:db:seed`, then each `Rails::Engine` subclass's
seeds load in `Rails::Engine.subclasses` order, then the host's `db:seed`; `thecore:db:init` runs
`db:create`, `db:migrate`, `thecore:db:seed`; `thecore:db:update` runs `thecore:db:init`;
`thecore:db:reset` runs `db:drop`, then `thecore:db:init`.

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (thecore_auth_commons#12, 2026-12-06) per thecore ADR 0014.

| guard | seam | kind | action |
| --- | --- | --- | --- |
| `app/models/ldap_server.rb:38` `defined?(super)` in `ransackable_attributes` (Ransack, brought by model_driven_api) | LDAP servers | A (proposed) | the "`admin_password` is not ransackable" half belongs where Ransack is loaded: model_driven_api's Phase A (model_driven_api#9) decides between moving it there and a kind B hook; until then the guard stays (security behaviour, not deleted) |
| `config/initializers/after_initialize.rb:7` `Ability` (unguarded: the host must define it) | Authorization | C | host contract: the host's `Ability` class, into which `ThecoreAuthCommonsCanCanCanConcern` is included; the Dummy app's `test/dummy/app/models/ability.rb` |
| `config/initializers/concern_cancancan.rb` `thecore_permission_subject`: `name.classify.safe_constantize`, kept only when an `ActiveRecord::Base` subclass | Authorization | C | host contract: `Target` rows name the host's models (seeded from `ApplicationRecord.subclasses`), else the rule applies to the symbol; both cases in AUTH-034 (`test/abilities_test.rb`) |
| `lib/thecore_auth_commons.rb:44-45, 140-143` `respond_to?(:name=)`, `:surname=`, `:name`, `:surname`, `:phone`, `:code` on `User` | OAuth sign-in, LDAP user import | C | host contract: the host's migrations add `users.name`, `surname`, `phone`, `code` (MyApp: the myapp ATOM); this gem's migrations don't; the Dummy app adds them (`test/dummy/db/migrate/20261212210000_add_profile_fields_to_users.rb`), AUTH-053 |
| `db/seeds.rb:11` `ApplicationRecord.subclasses` (unguarded: the host must define it) | Seeds and first admin | C | host contract: `Target` rows name the host's models; the Dummy app's `test/dummy/app/models/application_record.rb` |
| `sprockets-rails` only in the Gemfile | (thecore_background_jobs' jobs monitor) | C | host contract: the host's asset pipeline, which Mission Control - Jobs configures when the Dummy app boots |

Rails framework probes are not integrations (ADR 0014): `LoadRoutesBeforeWarden`'s
`respond_to?(:reload_routes_unless_loaded)` (Rails 7.2 had no lazy routes) was a dead branch once
the gemspec required Rails 8.1, and was deleted at the adoption. Guards inside the dependency
closure stay as they are: `config/initializers/omniauth.rb:1` `defined?(Devise::OmniAuth::UrlHelpers)`
(devise and omniauth are both runtime dependencies) and `lib/thecore_auth_commons.rb:156`
`respond_to?(:admin)` (this gem's own column). No dead branch (kind D) was found.
