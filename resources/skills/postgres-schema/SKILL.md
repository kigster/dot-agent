---
name: postgres-schema
description: "PostgreSQL schema design, migration safety and index conventions, and the router to the class-specific PostgreSQL skill. Start here for any PostgreSQL work: designing a table, writing or reviewing a migration, choosing a primary key, adding an index, naming tables or columns, soft delete or deleted_at versus physical deletes, foreign keys and ON DELETE, strong_migrations, schema_format, CREATE INDEX CONCURRENTLY, invalid index, partial index, reversible or irreversible migration, rollback, down migration, expand and contract, backfills, lock_timeout, NOT VALID and VALIDATE CONSTRAINT, table rewrite, uuidv7, timestamptz, N+1 and strict_loading, connection pooling, pgbouncer, pgvector, or third-party schemas such as stripe.* or plaid.*. Then load postgres-lax, postgres-strict or postgres-analytics as it directs."
---

# PostgreSQL schema design

## 1. Classify the application first

Every later rule depends on the class:

| Class          | Shape                                                                                                                         | Then load            |
| :------------- | :---------------------------------------------------------------------------------------------------------------------------- | :------------------- |
| `PG-lax`       | Non-critical OLTP. Speed over strictness: physical deletes, `ON DELETE CASCADE`, scales with read replicas.                   | `postgres-lax`       |
| `PG-strict`    | OLTP holding money, PII, health records or anything with legal consequence: immutability, audit trails, RLS, logical deletes. | `postgres-strict`    |
| `PG-analytics` | Warehouse: batch ingestion, partitions, materialized views, a few users running long queries.                                 | `postgres-analytics` |

The class is recorded in the project's `AGENTS.md` or `CLAUDE.md`. If it is missing, **stop and ask the application developers**, then write their answer there.

- **Default to `PG-lax`.** Most applications are.
- **Escalate per table.** A table holding money, PII, health data or legally consequential data follows the `PG-strict` rules (logical deletes, audit trail, explicit `ON DELETE`, locking discipline) while the rest of the schema stays lax. A social app with a `payments` table is a lax application with a few strict tables. An application is `PG-strict` as a whole when those tables are the product.

## 2. Read the core reference, then the class skill

1. [`references/core.md`](references/core.md) holds every rule that is true for all classes: naming, keys, deletes, indexes, money, timeouts, pooling, replicas, observability. Read it before writing schema.
1. Invoke the class skill by name and read its references. It carries only the deltas:
   - `postgres-lax`: replica topology, read/write routing, physical deletes.
   - `postgres-strict`: RLS, audit trails, encryption, locking, logical deletes.
   - `postgres-analytics`: partitioning, materialized views, batch ingestion.

Read the other references when the work reaches them:

- [`references/migrations.md`](references/migrations.md): before a migration touches a table with rows. Reversibility, concurrent index builds and the `INVALID` index a failed one leaves, transactional DDL, expand/contract, table rewrites, batched backfills.
- [`references/autovacuum.md`](references/autovacuum.md): before changing autovacuum settings, or deciding a wraparound warning can wait.

Out of scope: operating a database (backups, failover, monitoring) belongs to the `cloud-sql-postgresql:*` skills, and tuning a live query starts from `EXPLAIN (ANALYZE, BUFFERS)`.

## The rules that fail silently

These pass review and surface later as an outage, a lock or a leak. They hold for every class.

1. **A migration is a production operation.** Install `strong_migrations`. `add_index` on a populated table uses `algorithm: :concurrently` with `disable_ddl_transaction!`, alone in its migration.
1. **Every `ALTER TABLE` sets `lock_timeout`.** A migration waiting for its `ACCESS EXCLUSIVE` lock queues every later query behind it, so it takes the site down without ever running.
1. **`null: false` on an existing column takes three steps:** add `CHECK (col IS NOT NULL) NOT VALID`, `VALIDATE CONSTRAINT` in a separate migration, then `SET NOT NULL`, which PG 12+ accepts on the validated constraint's proof. A new column with a default is safe on PG 11+.
1. **Backfills run batched, in their own migration or task**, never in a transaction with DDL.
1. **Drops go through `ignored_columns`:** ignore, deploy, then drop, because old processes still run mid-deploy. **Renames use expand and contract:** add the new column, backfill, switch reads and writes, then ignore and drop the old one.
1. **`schema_format = :sql`.** `schema.rb` cannot represent triggers, functions, views or partitioned tables, so a database loaded from it silently lacks them.
1. **Primary keys carry no business meaning and are never composite.** On PG 18 use `uuidv7()`, which keeps the insert locality `uuidv4()` destroys; it does reveal creation time to anyone holding the ID.
1. **Every reference has a foreign key with `ON DELETE` stated.** Rails validations are not constraints, and an unstated `ON DELETE` is `NO ACTION`, a decision nobody made. The right value depends on the class.
1. **`timestamptz`, never `timestamp`.**
1. **Third-party data lives in its own schema** (`stripe.*`, `plaid.*`), never in `public`.
1. **Composite indexes order columns equality first, then range, then sort.** `(account_id, created_at)` serves `WHERE account_id = ? ORDER BY created_at DESC LIMIT 20`; `(created_at, account_id)` does not. Selectivity only breaks ties.

## Migrations in any framework

Rails, sqlx and the rest each manage migrations differently. Every app keeps the same layout:

- Migrations live in `db/migrations/` of the app they belong to.
- Database configuration lives in `db/config/database.yml`, as in Rails. Outside Ruby, parse that YAML and fill environment values with [Liquid](https://docs.rs/liquid/latest/liquid/) tags.
- Every up migration has a down migration.
- One migration makes one change: a table created or altered, or one backfill, with its constraints, indexes and foreign keys.
- When the framework's commands are awkward, wrap them in the justfile: `just db-migrate` applies all pending, `just db-migrate-up [<number>]` and `just db-migrate-down [<number>]` apply or revert one, defaulting to the latest.
