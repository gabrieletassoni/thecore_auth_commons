# Authorization

> Moved verbatim from `CLAUDE.md` on 2026-11-11 (authorization pipeline, permission resolution order, multiple roles). `CLAUDE.md` points here; keep this file accurate whenever the behaviour it describes changes.

## Authorization pipeline

### can + can is always additive

CanCan "last wins" applies **only when `cannot` is involved**. Two `can` rules on the same target are purely additive: calling `can :read, Task` after `can :manage, Task` does **not** reduce the permission — `can?(:manage, Task)` still returns `true`. The only way to revoke a previously granted ability is with an explicit `cannot`.

### Permission resolution order

`Ability#initialize` executes four layers (CanCan **last-wins**):

1. `Abilities::ThecoreAuthCommons` — admin gets `can :manage, :all`; no one can `create Action`; no one can destroy their own User record.
2. All other `Abilities::*` constants defined anywhere in the app (discovered via `Abilities.constants(false)`).
3. **Database permissions** — every `Permission` linked to `user` via `roles → permission_roles → permissions`, ordered by `permission.id` (not by role assignment date or order), translated literally into:

```ruby
send(predicate.name.to_sym, action.name.to_sym, thecore_permission_subject(target.name))
# thecore_permission_subject: the model target.name.classify names, else target.name.to_sym
# (`all`, `dashboard`): never another Ruby constant (`file` is :file, not File; AUTH-034, #22)
```

4. **`FinalAbilities::*`**: every class defined in the `FinalAbilities` module, in name order. This gem defines `FinalAbilities::ThecoreAuthCommons` (`config/initializers/final_abilities.rb`: nobody creates or destroys an `Action`, AUTH-040, #26; log tables, every model whose class name ends in `Log`, only for admins, AUTH-097, #56). A gem puts there the rules no role permission may lift (thecore ADR 0014 kind B; AUTH-029, thecore_ui_rails_admin#36): thecore_ui_rails_admin's `cannot`s on Settings and `Action`. Rules a role should be able to override stay in `Abilities::*`.

"Final" means final among these four layers: a rule the host's own `Ability` adds after the concern's `initialize` (e.g. in a subclass or a method it calls later) still comes after them.

The concern is injected via `Ability.include(ThecoreAuthCommonsCanCanCanConcern)` in `config.to_prepare` (`after_initialize.rb`): at boot and again after every code reload in development, which replaces `Ability` with a fresh class (AUTH-036, #24; until 3.15.0 it was `after_initialize`, so a reload left everyone without rules). The host app's `Ability` class must exist; this engine does not define it.

### Multiple roles on the same user

When a user has more than one role, **all permissions from all roles are applied** in a single pass ordered by `permission.id`. The date or sequence in which roles were assigned (`RoleUser` records) is irrelevant — only the numeric `id` of the `Permission` row determines application order.

Because all seeded permissions use the `can` predicate, the result is always the **union** of the two roles' permission sets. A `can :read` on a target where another role already granted `can :manage` does not downgrade the ability — CanCan's rules are additive for `can`, and only `cannot` can revoke a prior grant.

**Example — user with both Pianificatore and Manutentore:**

| Target | Pianificatore | Manutentore | Effective |
|--------|--------------|-------------|-----------|
| `Task` | `manage` | `read` | `manage` — `can :read` is redundant after `can :manage` |
| `Report` | `read` | `manage` | `manage` — the higher-id `can :manage` is additive |
| `TimeTable` | — | `manage` | `manage` |
| `Filter` | `manage` | — | `manage` |
| `Project`, `Customer`, `Site`, `Assignment`, `TaskType` | `read` | `read` | `read` |
| `User`, `Unavailability`, `UnavailabilityType` | `read` | — | `read` |
| `PostInterventionActivity` | — | `read` | `read` |

The effective set is `manage` on Task, Filter, Milestone, Link, Report, TimeTable and `read` on all reference models from both roles — regardless of assignment order.
