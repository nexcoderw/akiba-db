# Akiba Database

`@nexcoderw/akiba-db` is the canonical PostgreSQL schema, migration history and NestJS database library
for Akiba, an enterprise multi-tenant inventory SaaS foundation. The future `akiba-api` owns HTTP,
authentication flows, effective authorization and business operations. Consumers install an exact
package version and import its root API; they do not copy schemas or run migrations at application startup.

## Current foundation and scope

The schema retains 30 foundation models and 14 enums: global users and password credentials;
platform staff, roles and permissions; platform sessions, encrypted TOTP, recovery codes and MFA
challenges; organizations with unique slugs/lifecycle; organization access memberships, roles and
assignments and versioned organization permission mappings; owner invitations, encrypted delivery, enrollment and acceptance records; owner sessions;
global mailbox proofs and identity security audits; platform security notifications; and organization/platform/ownership audits.
SQL preserves restrictive relations, tenant-composite
foreign keys, scoped indexes, integrity checks, audit timestamps and onboarding guards.

`DatabaseModule`, `PrismaService`, `loadDatabaseConfig` and `TenantTransactionService` remain public.
Prisma has one lifecycle-managed pool per registered module. Tenant transactions parameterize
`app.current_organization_id` and `app.current_branch_id` locally to the transaction, clearing them
on commit/rollback. UUID validation is not authorization. There is no Branch model or RLS policy.

Inventory models, warehouses, stock movements, products, suppliers, sales, verified custom domains
and full tenant authorization remain planned. No broad seed, default
administrator, application server or frontend is supplied. Commercial customer plans, subscriptions,
payments and reminders were retired from the active schema in Task 001.

The Step 4 forward migration adds a version-controlled organization permission catalog, tenant-composite
role-permission mappings, case-insensitive role-name uniqueness, role and membership authorization
versions, and append-only authorization audit records. Existing role assignments are retained.
The eight catalog rows are migration data, not runtime-created privileges. A custom role cannot use
the protected owner key or reserved administrative names. Assignment and permission mapping foreign
keys use organization-leading composites. The API owns all effective-permission and lifecycle policy;
these schema constraints do not themselves authorize a request. Review case-insensitive duplicate
role names and legacy reserved identifiers before applying this migration; conflicts make deployment
fail safely.

The Step 5 forward migration binds every new active owner session to either one
organization membership or one enrollment challenge. The API validates active membership or
verified challenge state at issuance and on every request. Composite foreign keys tie the
selected organization, membership/proof and global user together. It revokes legacy unbound
sessions and adds an index for membership-scoped revocation. Existing browsers must sign in
again after deployment. Review the migration SQL and current development drift before deploy;
apply it in a maintenance window, then regenerate the client and build this package before
building the API. The migration never provisions a database or role. If deployment fails,
retain the current applied history and prepare a reviewed forward repair; do not reset Neon.

## First platform owner enrollment storage

`PlatformOwnerEnrollment` is separate from login/session proofs. The additive draft migration
`20261119080000_platform_owner_enrollment` stores one operator-issued setup record per staff identity,
mailbox/session digests, pending password hash, encrypted TOTP material and bounded lifecycle counters.
Its trigger restricts writes to the sole pending system owner and prevents proof/attempt rollback.
It adds no administrative HTTP workflow or database reset. The API owns delivery, password policy,
mailbox exchange, TOTP verification, activation and audit writes.

This SQL was authored without a connected datasource diff or deployment. Before applying it, the human
must review approved development status/drift, compare `npm run migration:review` with the authored SQL
and inspect its custom constraints/trigger. Then use the guarded migration deployment and integration
workflow below. Generate/build this package before the dependent API. Update API CI's reviewed DB
source revision after committing. Existing applied migrations remain unchanged; code rollback does not
undo this additive table. Do not drop it to repair a failed deployment; prepare a reviewed forward fix.
Offline storage-contract tests are included but have not been run. Live constraints, concurrent
activation, trigger ordering and guarded integration verification remain human release gates.

## Technology and layout

Use npm 10+ and Node.js `^20.19.0 || ^22.12.0 || >=24.0.0` (CI uses Node 22). Actual dependencies are
Prisma 7, `@prisma/adapter-pg`, `pg`, strict TypeScript/NodeNext ESM, NestJS 11 peers, Jest/ts-jest,
ESLint and Prettier. Neon supports standard PostgreSQL clients; the existing adapter is retained.
The historical chain requires PostgreSQL `citext` and `btree_gist` extension support.

```text
.agents/                      mandatory engineering rules
.github/workflows/            offline package verification
neon.environments.json        approved non-secret branch endpoint identities
prisma/schema.prisma          canonical models and enums
prisma/migrations/            immutable SQL history
prisma.config.ts              guarded direct datasource or offline schema commands
scripts/                      environment validation, migration and integration runners
src/config/                   immutable runtime configuration
src/database/                 Nest lifecycle and tenant transactions
src/types/                    database contracts
src/generated/prisma/         ignored Prisma-generated TypeScript
src/index.ts                  package root exports
test/unit/                    offline tests, schema/SQL and safety contracts
test/integration/             development-only PostgreSQL suites and scoped fixtures
```

Generation writes ignored client sources, then build compiles them and authored TypeScript to `dist/`
with declarations. Only `dist/` and README ship in the package. CLI scripts and branch approvals belong
to this repository, not the published runtime library. No dependency or adapter replacement is required.

## Exactly two Neon environments

Use the existing default database and Neon-managed owner in exactly two persistent branches:
`development` and `production`. Do not provision extra databases or custom PostgreSQL users/roles.
Keep development synthetic and independent of real organization data; never copy production rows into it.
No Neon console/API resource is created or modified by these scripts.

Only two templates are tracked:

- `.env.local.example` → ignored `.env.local` for development.
- `.env.production.example` → optional ignored `.env.production` for production.

Each contains `NODE_ENV`, `DATABASE_URL` and `DIRECT_DATABASE_URL`. The pooled URL serves runtime
queries; the direct URL serves administrative commands. They must use the **same database and managed
owner/password on the same branch**, not independent resources. Copy exact Neon connection strings;
placeholders do not provision anything. TLS is required. New templates use `sslmode=verify-full` to
request certificate and hostname verification explicitly; existing `sslmode=require` URLs remain
accepted. Optional Neon `channel_binding=require` is accepted. Routing overrides and
duplicate/unsupported URL options are rejected by repository tools.
Runtime also supports `DATABASE_POOL_MAX` (default 10 per process) and
`DATABASE_CONNECTION_TIMEOUT_MS` (default 10000); both must be positive integers.

```bash
# From api/db in this workspace, or the standalone repository root:
npm ci
cp .env.local.example .env.local
```

Fill the two URLs privately. Then an operator must verify each branch in Neon and fill
`neon.environments.json` with its direct hostname, default database and existing managed username.
Development commands require the approved development endpoint and matching pooled/direct credentials;
they can run while the production hostname is blank. Production commands require their own independently
approved endpoint and injected credentials. Once both are filled, their direct hosts must differ. A blank
hostname means that branch has not been approved. Pooled and direct hosts from one URL pair identify the
same branch and cannot fill both entries. This file contains identities, never passwords or complete
connection URLs. It prevents
a production URL mislabeled as development (or the reverse) from being accepted. Protect review of
this trust configuration; it is not a live Neon API attestation and must be updated when endpoints change.

Development tools load only `.env.local`. Complete injected development credentials are also supported;
conflicting injected/local values fail. Production tools require an already injected
`NODE_ENV=production`, load only the optional `.env.production`, and accept a complete injected URL
pair without any physical file. Injected production credentials take precedence; partial pairs or
mixed identities fail. No connection URL fallback exists. The runtime library loads no dotenv files;
`akiba-api` must load its selected environment and validate before accepting traffic.

## Offline validation and client generation

No credentials, environment file, fabricated URL or live database is required:

```bash
npm run prisma:format
npm run prisma:validate
npm run prisma:generate
npm run format:check
npm run lint
npm run typecheck
npm test
npm run build
node --input-type=module -e "await import('@nexcoderw/akiba-db')"
```

`npm test` and `npm run test:unit` run only the offline unit project. CI validates/generates, checks
formatting/lint/types, runs unit tests, builds and loads compiled exports. CI has no database secrets,
provisioning, automatic migration, publication or deployment job.

## Shadow-free migration workflow

The installed Prisma 7.10 CLI supports a current-datasource-to-schema diff without provisioning another
database. All connected scripts validate the selected branch before invoking Prisma. Only reviewed
status, datasource/schema diff and deploy operations are supported by this configuration.

1. Start a controlled development window, confirm approved endpoints, and run status plus a drift
   check **before** editing the schema:

   ```bash
   npm run migration:status
   npm run migration:check
   ```

2. With history synchronized, edit `prisma/schema.prisma`, validate it, and draft SQL:

   ```bash
   npm run prisma:validate
   npm run --silent migration:diff > /tmp/akiba-change.sql
   ```

   Check the exit status before using the output. The wrapper verifies migration status first and
   routes its diagnostic output to stderr, keeping stdout for SQL. Internally it uses
   `prisma migrate diff --from-config-datasource --to-schema prisma/schema.prisma --script`.
   It does not execute the SQL. Review destructive statements, locks, data backfills and compatibility.

3. Manually create a new `prisma/migrations/<UTC timestamp>_<snake_case_description>/migration.sql`
   containing the reviewed SQL. Add/review custom SQL for CHECK constraints, partial indexes, RLS,
   functions, triggers and other features Prisma does not fully represent. A clean Prisma diff cannot
   certify those controls. Never pipe the draft into execution or rewrite applied SQL.

4. Apply only committed/reviewed migrations to development, then verify:

   ```bash
   npm run migration:deploy
   npm run migration:status
   npm run migration:check
   npm run prisma:validate
   npm run prisma:generate
   npm run test:integration
   ```

`migration:check` uses `--exit-code`: 0 means no Prisma-supported schema difference, 2 means a
difference, 1 means an error. It checks history status first. It is a schema comparison, not full
migration replay or complete manual-SQL drift detection. Review custom objects separately using
catalog queries and the retained integration tests. This two-environment workflow does not prove
fresh replay unless an independently authorized environment/resource is available; none is created.

### Production deployment and recovery

Use a protected deployment process with explicit human approval, target verification, compatible
clients, a restorable backup and SQL/lock review. Inject production secrets; do not put URLs in commands:

```bash
NODE_ENV=production npm run migration:production:status
NODE_ENV=production npm run migration:production:deploy
NODE_ENV=production npm run migration:production:status
NODE_ENV=production npm run migration:production:check
```

A pending migration makes status nonzero; inspect the pending list rather than treating this as drift
proof or bypassing a failed migration. Deployment applies tracked pending SQL using Prisma's normal
migration locking. The repository does not grant approval, invoke deployment automatically, reset
schema/data or provision PostgreSQL roles. Do not overlap migration operations with integration tests.
After failures, inspect the exact migration record and transaction outcome, then use reviewed forward
recovery. Never falsely resolve unapplied SQL as applied or change historical checksums.

All inherited migration SQL, including the Task 001 retirement, remains unchanged. The retirement is
still guarded: it locks all eight retired commercial tables and aborts if any rows exist, including
financial/audit records. Unexpected dependencies also abort. A populated target requires a separate
approved archival/retention plan; do not bypass its guard. Historical references to former disposable
validation infrastructure remain only in immutable SQL comments to avoid checksum conflicts.

## Integration tests on development

All ten useful integration suites are retained. Run them only during an **exclusive synthetic
development maintenance window** after stopping applications, workers and other clients:

```bash
npm run test:integration
```

The runner refuses production and unexpected arguments, validates the approved pooled/direct pair,
opens a direct coordinator session, checks actual database/user, acquires a session advisory lease,
refuses other existing client sessions and verifies every local migration's completed checksum. It
then launches Jest serially and periodically verifies that the original coordinator session still owns
its lease. A lost lease stops the child run. Every suite verifies the live coordinator/lease through its actual Prisma
connection before fixture writes or cleanup. Direct Jest invocation lacks this coordinator and fails.
A second cooperating runner cannot start. Coordinator connection loss terminates the child runner.
The coordinator PID is transient process coordination, not persistent database data or a new configured
connection/marker. Nothing is provisioned, and migrations are never applied automatically by tests.

Fixture writes use reserved UUIDs and synthetic example-domain identities. Cleanup is restricted to
those exact fixtures and ordered through restrictive references; rollback, partial setup, concurrency
and sentinel-preservation coverage remains. These tests intentionally commit some temporary fixture
rows to test races and persistence, so they cannot all run inside one rollback transaction. A stopped
process can leave tracked synthetic records requiring deliberate, scoped recovery; never blanket-delete.

The advisory lease coordinates test runners, not uncooperative applications or administrators. Keep the
maintenance window exclusive for its entire duration; the startup session check cannot stop a later
application connection. If this cannot be ensured, keep the integration run blocked. Missing credentials,
endpoint approvals, access, synchronized migrations or exclusive access is a failure, never a silent skip.

## Tenant isolation and owner-role limitations

The managed Neon owner is used for both runtime and administrative connections as requested. No custom
role/user provisioning or replacement grants are introduced. Existing PUBLIC revokes, integrity
constraints, transaction handling, tenant-composite relationships and audit controls remain.

**Complete organization isolation is not implemented or verified.** No migration enables RLS, creates
policies or forces RLS. The current `TenantTransactionService` establishes context only; it does not
restrict a broad query. Ownership commonly bypasses RLS, and Neon managed administrative membership can
include BYPASSRLS. FORCE RLS does not constrain a BYPASSRLS identity. Default-owner use also permits DDL
and audit mutation beyond a least-privilege runtime account. These are acknowledged production-security
limitations, not fixed by simpler environment files or passing owner-based constraint tests.

Before enabling live tenant traffic, verify actual role attributes/memberships, table ownership,
`relrowsecurity`, `relforcerowsecurity` and `pg_policies`, then implement a reviewed enforceable
isolation design compatible with the chosen identity. `akiba-api` must authenticate and authorize live
user, membership, organization and permission state, scope every query/nested relation/write and audit
privileged work. A slug, subdomain, header, UUID or active status alone is not authorization. Subdomains
such as `musomesa.akiba.com` and platform routing at `admin.akiba.com` remain planned, including domain
ownership verification. Never expose owner credentials to a tenant or browser.

Password/session/MFA/enrollment rows are persistence, not complete authentication flows. Protect
password hashes, token digests, encrypted invitation/email material and MFA keys; consume one-time proof
atomically and reconcile uncertain provider outcomes without blind resend. Preserve TLS, managed
secrets, redacted logging, UTC timestamps, bounded queries and short transactions. Retention/erasure
policies for identities, encrypted delivery data, audits and backups still need dedicated review.

## Task 001 audit and remaining verification

| Requirement                                                                           | Status after repository inspection                    |
| ------------------------------------------------------------------------------------- | ----------------------------------------------------- |
| Akiba package/repository identity and authored branding                               | PASS                                                  |
| Commercial-domain removal from active schema/client                                   | PASS                                                  |
| Reusable organization, identity, roles, MFA, sessions, onboarding and audits retained | PASS                                                  |
| Tenant transaction context and composite relationship safeguards retained             | PASS                                                  |
| Schema/migration files preserved through Task 002                                     | PASS                                                  |
| Tenant isolation as a complete production security boundary                           | PARTIAL: no RLS or complete authorization enforcement |
| Migration replay, applied status and populated-target retirement                      | NOT VERIFIED without approved Neon access             |
| Actual Neon role ownership/privileges and production readiness                        | NOT VERIFIED                                          |

Unit, type, lint, build and package verification must be reported from executed results; this table
never substitutes for a live deployment audit. Task 002 changes no models, enums or migration SQL.
The next phase should first verify development migration/SQL integrity, then implement organization
permission mappings, trusted administrator provisioning and enforceable tenant authorization before
introducing inventory features.

## Consuming and contributing

After a separately verified release, `akiba-api` pins `@nexcoderw/akiba-db@0.2.0`, loads its runtime
pooled `DATABASE_URL`, registers `DatabaseModule.forRoot(loadDatabaseConfig())` once and enables Nest
shutdown hooks. Consumers receive generated client code and declarations without generation. Package
rollback cannot recreate retired tables; coordinate compatible clients and reviewed database recovery.

Read [AGENTS.md](AGENTS.md) and [.agents/README.md](.agents/README.md) before changes. Default agent
command/Git restrictions remain unless a human task explicitly authorizes verification. No commit,
push, publication, resource provisioning or production change is automatic.

Technical references: [Prisma 7 CLI](https://www.prisma.io/docs/orm/v7/reference/prisma-cli-reference),
[PostgreSQL/Neon compatibility](https://www.prisma.io/docs/orm/v7/core-concepts/supported-databases/postgresql),
[Neon connections](https://neon.com/docs/guides/prisma),
[Neon managed roles](https://neon.com/docs/manage/roles), and
[PostgreSQL row security](https://www.postgresql.org/docs/current/ddl-rowsecurity.html).

## Tenant security diagnostics

Human-only, read-only diagnostics on the existing approved development branch:

```bash
npm run security:tenant:audit
```

The command reuses the guarded pooled/direct environment approval, verifies the connected database
and managed user, opens a read-only transaction and reports role attributes/memberships, table owners,
RLS/FORCE RLS activation, policies and table privileges. It creates no role, database, schema or policy
and accepts no production target/arguments. Exit 2 means the observed configuration blocks a database
isolation claim; exit 1 means diagnostics failed. Even active RLS requires independent policy review.
No diagnostic result has been produced during implementation.

Configuration failures identify the missing approval or invalid setting without printing URLs or
passwords. Known connection failures report a safe category; raw driver messages remain private.
If production is still unapproved, supply its independently verified direct hostname before retrying;
never reuse the development hostname to satisfy the guard.

TenantTransactionService now captures validated IDs before scheduling and rejects nested calls in an
asynchronous chain. Reuse the existing callback client instead of opening another tenant scope.
Concurrent independent calls remain supported. These changes do not add RLS or authorize identities;
API membership and explicit query predicates remain mandatory. Existing live rollback/pool and
composite-relationship suites are retained under the guarded development runner. After human checks
and committing these fixes, update the API CI database revision before releasing either package.

## Identity and credential expansion

The forward identity_credential_foundation migration adds a terminal DISABLED global account state,
User.identityVersion, and credential version/normalization/disabledAt metadata. Existing passwords are
neither rehashed nor reset: normalization defaults to raw to preserve their original verification bytes.
New API-owned writes explicitly use NFC. User and PasswordCredential remain global, with a restrictive
one-to-one relationship; organization membership and platform privileges remain separate assignments.

User.email retains indexed CITEXT uniqueness. API email handling canonicalizes ASCII local parts and
IDNA domains; the SQL check rejects unsupported stored syntax and overlong identities. Historical
mixed-case ASCII addresses remain compatible with case-insensitive lookup. Review existing data
before deployment: validation intentionally refuses unsupported rows rather than silently changing them.
The migration supplies no data cleanup or credential conversion. Legacy credential contents and live
compatibility remain unverified until the operator completes development checks.

UserEmailVerificationChallenge contains only a digest, target address, identity version and bounded
lifetime/consumption state. The API owns proof generation, authorized issuance and atomic consumption.
The email-change trigger clears old verification and advances identity version even for direct SQL
writes. The authorized verified-change workflow writes its new proof timestamp in a subsequent
statement inside the same transaction; an email write alone never retains its old mailbox proof.

IdentitySecurityAuditEvent stores actual identity/credential actions, actor references, versions and
request correlation without credential or mailbox contents. Constraints reject absent/mismatched
actors. Update/delete triggers protect ordinary audit writes; privileged owners still have DDL powers,
so this is not a least-privilege or tamper-proof database role guarantee. New integration tests force
audit operations to roll back and never disable these controls for cleanup.

Password-change, suspension and compromise workflows update versions and revoke dependent sessions
and proofs atomically in the API. Live authentication reads reject disabled credentials and inactive or
unverified global accounts. No new login, email delivery, MFA-reset or password-reset endpoint is added.
Argon2id, NFC, password blocklists and frontend-safe errors belong to the API, not this library.

Human review order: verify current development migration status, capture/review the datasource/schema
diff, compare it with the authored SQL and its integrity guards, then commit and deploy the reviewed
forward migration. Use npm run migration:status, npm run migration:diff and npm run migration:check
as documented above. The enum expansion is outside the following DDL transaction; if later validation
fails, retain that harmless enum addition and resolve the failed migration through reviewed forward
recovery. Never reset a database or remove existing identities to make validation pass.

Generate Prisma Client and build this package before the API. Set the API repository variable
AKIBA_DB_SOURCE_REVISION to the reviewed DB commit; CI requires a full immutable hash rather than
silently selecting an old schema or main. No dependency version, generated client or lockfile is
hand-authored. Live migrations, owner privilege diagnostics, RLS and integration tests were not run by
the agent. Database-enforced tenant isolation remains BLOCKED under the current no-RLS owner policy.

## Platform authentication auditing

The forward `20261111180000_platform_authentication_audit` migration expands the existing
`IdentitySecurityAuditEvent` CHECK constraints for primary authentication, rejected MFA, session
issuance, session revocation and pending-challenge revocation. Authentication actors must match the
subject user; enrollment and administrator actors cannot label their events as authentication facts.
Existing restrictive foreign keys and append-only triggers remain in force. No table, Prisma field,
credential, database or PostgreSQL role is added.

Review development migration status and drift before deploying the SQL in a maintenance window.
The CHECK expansion requires a table lock; timeout rolls the DDL transaction back. Deploy this
migration before the API authentication changes: a missing audit contract makes those API
transactions fail closed. The Prisma schema and public package types remain compatible with 0.2.0
through the approved local dependency; update the API CI database revision after reviewing the DB
commits. The added integration cases exercise real constraints with synthetic records and roll
their audit writes back. They have not been executed by the agent.

## Platform MFA management expansion

`20261114120000_platform_mfa_management` is a draft forward migration pending human development
status/drift preflight, SQL review and deployment. It must follow the authentication audit migration.
It adds no Neon resource or PostgreSQL role and does not rewrite applied history. Review locks,
backup/forward-recovery and deliberate platform logout before approval. Keep API MFA management
disabled and stop old API/worker processes during deployment: old clients do not populate the new
method/version contract. The migration revokes all active legacy platform sessions and consumes
pending login challenges because historical rows cannot establish which MFA method issued them.

PlatformStaff receives MFA/recovery generation counters; PlatformAdminSession records authentication
method and its MFA generation. Full TOTP, restricted recovery, email verification and legacy methods
remain distinguishable by API policy. PlatformTotpCredential retains its unique staff-owned slot and
adds a safe label/version. PlatformRecoveryCode adds generation and verifier-version fields; v1
remains compatible until rotation and new API writes use a purpose-separated HMAC v2 verifier.

PlatformMfaChallenge is reused for login, step-up and pending enrollment. New proofs bind the staff,
session, purpose, operation, target and security versions. Composite session/factor foreign keys prevent
cross-staff references. CHECKs require explicit management operations, short expiry, valid versions
and complete authenticated-encryption metadata for enrollment; no plaintext secret column exists.
A partial unique index bounds each staff identity to one unconsumed proof per management purpose.
The API supersedes earlier management proofs and never extends an enrollment's original deadline.

Database triggers serialize against the staff row, preserve factor ownership, prevent deletion or
disablement/unverification of the final active factor for non-revoked staff, and maintain the factor
version. Verified activation/replacement increments MFA/recovery generations, revokes all platform
sessions and unconsumed challenges and invalidates unused recovery verifiers in the same transaction.
Label and last-use/replay updates preserve the version. Retirement of reserved synthetic staff permits
ordinary fixture cleanup without disabling constraints. The API supplies recent reauthentication,
encrypted setup, TOTP/recovery verification, purpose checks, conditional consumption, audit and
notification orchestration; these database structures never grant HTTP authority by themselves.

PlatformSecurityNotification is the only new model: approved event/verified recipient/request ID,
queued/sending/sent/uncertain/failed state, provider message ID and timestamps. It contains no setup secret, proof or raw
recovery code. A queue index supports bounded reservation, while restrictive staff references and
status/event/recipient checks protect ordinary writes. The API worker uses a conditional reservation
and provider idempotency key, never a blind retry after uncertain delivery. Outbox retention and
operator reconciliation remain required. Existing identity-audit CHECKs expand for MFA events while
append-only triggers, actor checks and restrictive references remain intact. No RLS policy is added;
managed-owner connections still do not demonstrate tenant isolation.

After reviewing current history, compare the development datasource/schema SQL with this draft,
including all custom CHECKs and triggers. A clean Prisma diff alone cannot validate those controls.
Run the following as a human, stopping on any unexpected status or diff:

```bash
npm run migration:status
npm run migration:review
```

Status may report this draft as pending. `migration:review` performs only the guarded development
datasource-to-schema SQL diff even with a pending draft; it neither deploys nor marks migrations
applied. Stop on unexpected history or connection errors. Ordinary `migration:diff` and
`migration:check` retain their synchronized-history requirement. There is no production review bypass.

After explicit SQL review and approval in an exclusive development window:

```bash
npm run migration:deploy
npm run prisma:format
npm run prisma:validate
npm run prisma:generate
npm run format
npm run lint
npm run typecheck
npm run test:unit
npm run build
npm run migration:check
npm run test:integration
```

Generate and build this package before API type checks; new fields are absent from an old client.
Keep the API's approved sibling dependency and update its CI DB revision to the reviewed immutable
commit. No package publish/version bump or generated artifact is supplied. Unit export expectations
include the new notification model; guarded synthetic integration cases cover final-factor denial,
replacement and TOTP/recovery races, session/code invalidation, composite proof ownership, pending
encryption constraints and rollback on audit failure. These checks are authored, NOT VERIFIED until
human output is available. No production deployment or live validation was performed by the agent.

## Step 13 database release assessment

Inspected main baseline: `06e62b3e220b2b952197f9042a4cd9a4cc4eb8b5`; cached origin/main matched,
but remote freshness was not fetched. No live database command was executed. The Step 13 change in
this repository disables checkout credential persistence during CI build/test steps. It adds no
model, migration, database, PostgreSQL role or grant. CI execution is NOT VERIFIED.

Production remains NO-GO. Actual runtime user, memberships, BYPASSRLS, ownership, RLS/FORCE RLS,
policies and grants are NOT VERIFIED. Source history has no tenant RLS policies. Existing owner-based
tests and transaction-local settings cannot establish independent database-enforced read isolation.
The API README contains the finding matrix, application threat model and ten production release gates.

REQUIRES OWNER APPROVAL: consider a narrowly scoped non-owner/non-BYPASSRLS runtime identity and
reviewed policies if necessary to satisfy isolation. Inventory effective grants and ownership first;
design tenant policies and separate narrow platform/worker authority; authorize role/privilege changes;
test on the existing synthetic development branch, including cross-tenant reads/writes and rollback;
review client compatibility and forward recovery before a protected production rollout. No role is
created by this proposal, and a privileged owner connection must not be an implicit runtime fallback.

Human diagnostics: `npm run security:tenant:audit` is the existing guarded read-only development
command. Its result must be reviewed; absence of a connection error is not an isolation PASS.
Review migration status/checksums and schema drift before any deploy; inspect custom SQL separately.
Demonstrate backup/PITR access, a synthetic restore rehearsal, restricted backup access, named incident
ownership and forward-recovery procedures. Provider backup availability alone is not restore evidence.

## Platform subscriptions

The platform subscription migration adds a versioned plan catalog, a seeded feature directory,
organization subscription assignments, and append-only audit records. Published versions and
their feature links are immutable. Assignments reference only published versions. The API selects
the most recent effective assignment and evaluates expiry and organization status. These schema
constraints supplement API authorization and do not establish database-enforced tenant isolation.

Run the development status and migration review commands before approving the new SQL. Inspect
the custom triggers and revocations alongside the generated schema diff. Verify draft edits,
published-version immutability, published-only assignments and tenant-scoped effective access
on the existing development branch before preparing the protected production rollout.

### Seed five editable subscription plans

Run the seed manually after the platform subscription migration is applied and a Platform Owner
is active. Review the five names and slugs in `scripts/seed-subscription-plans.mjs` before running
it. Confirm the selected Neon branch in the console. The seed uses the same approved endpoint
checks and direct connection as the migration commands.

Supply the staff UUID of the Platform Owner authorizing the seed. In the selected branch's Neon SQL
Editor, identify the correct owner privately.

```sql
SELECT s.id AS platform_staff_id, u.email
FROM public.platform_staff s
JOIN public.users u ON u.id = s.user_id
JOIN public.platform_staff_roles sr ON sr.platform_staff_id = s.id
JOIN public.platform_roles r ON r.id = sr.platform_role_id
WHERE s.status = 'active' AND u.status = 'active' AND u.email_verified_at IS NOT NULL
  AND r.key = 'platform.owner' AND r.is_system;
```

From the database repository, run the command for the intended target with that staff UUID.

```bash
printf 'Platform Owner staff UUID: '
read -r PLATFORM_STAFF_ID
env -u DATABASE_URL -u DIRECT_DATABASE_URL NODE_ENV=production \
  node scripts/seed-subscription-plans.mjs production "$PLATFORM_STAFF_ID"
```

For the approved development branch, use `NODE_ENV=development` and pass `development` as the
script's first argument. The development command requires the approved development connection pair.

The seed creates version 1 drafts and their audit events in one transaction. It adds no feature
links or organization assignments. The result lists created and skipped slugs. A rerun skips any
existing plan slug and preserves edits. If the outcome is uncertain, rerun on the same target and
check the catalog. In Admin, open **Subscriptions → Plans**, edit a draft to add or remove features,
then publish it when it is ready. To change features after publication, start a new version.
