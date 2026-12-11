# Akoma Fitness Studio: Data Foundation

A PostgreSQL database and a Java data-access layer that replace Akoma Fitness Studio's
spreadsheets. They answer the owner's questions, make it impossible to book a class past its
capacity, keep every member's plan and booking history, and record who changed prices, plans
and bookings, and when.

**Start with [MODEL.md](MODEL.md):** the conceptual and logical ERDs, the ambiguity log, and the
design rationale, including a table of every business rule with how it is enforced and how it
is proven. The questions the database answers are in
[BUSINESS_QUESTIONS.md](BUSINESS_QUESTIONS.md).

## What is where

| Path | Purpose |
|---|---|
| `data/*.csv` | The studio's raw spreadsheet exports, as provided |
| `MODEL.md` | ERDs (Mermaid), ambiguity log, design rationale |
| `sql/00_explore_raw.sql` | Loads the CSVs as they are into the `staging` (scratch) schema and measures what is wrong |
| `sql/01_schema.sql` | The `studio` schema in third normal form: keys, constraints, delete rules |
| `sql/02_capacity_guard.sql` | Triggers that make overbooking impossible, even under concurrent bookings |
| `sql/03_audit.sql` | Append-only audit trail, and least-privilege grants for the application role |
| `sql/04_seed.sql` | Moves the cleaned data from staging into `studio`; the schema's own rules refuse the bad rows |
| `sql/05_rule_checks.sql` | 15 checks proving each business rule refuses bad data (rolled back) |
| `sql/06_business_queries.sql` | The five business questions, each with a one-line note |
| `sql/07_improvement.sql` | Improvement: `v_session_availability` plus an index, with `EXPLAIN ANALYZE` evidence |
| `sql/rebuild.sql` | Runs 00, 01, 02, 03, 04, 07 and 05 in order |
| `java/` | Maven project: JDBC data-access layer for members and class sessions, a demo, and tests |

## Requirements

- PostgreSQL 14 or later (developed and tested on PostgreSQL 19), with `psql` on the PATH
- Java 21 or later, and Maven 3.9 or later

## One-time setup

The database and the application role live at server level, so they are created once by hand.
The role's password is chosen by you and never committed.

```powershell
psql -U postgres -h localhost -c "CREATE DATABASE akoma;"
psql -U postgres -h localhost -c "CREATE ROLE akoma_app LOGIN;"
psql -U postgres -h localhost -d akoma -c "\password akoma_app"
```

So that `psql` and the Java driver do not ask for passwords, put them in a pgpass file
(Windows: `%APPDATA%\postgresql\pgpass.conf`; macOS/Linux: `~/.pgpass` with permissions `600`):

```
localhost:5432:*:postgres:YOUR_POSTGRES_PASSWORD
localhost:5432:akoma:akoma_app:YOUR_APP_PASSWORD
```

## Build the database

From the repository root:

```powershell
psql -U postgres -h localhost -d akoma -f sql/rebuild.sql
```

It rebuilds everything from the CSVs and ends with 15 `PASS` lines from the rule checks. The seed
reports the two export rows the database refused: booking 94 (the ninth place in an eight-place
class) and booking 95 (a duplicate booking).

## Answer the business questions

```powershell
psql -U postgres -h localhost -d akoma -P pager=off -f sql/06_business_queries.sql
```

## Run the Java demo and tests

The application connects as `akoma_app`. Connection details come from environment variables, never
from code; the password comes from `AKOMA_DB_PASSWORD` or, if that is unset, the pgpass file.

```powershell
$env:AKOMA_DB_URL = 'jdbc:postgresql://localhost:5432/akoma'
$env:AKOMA_DB_USER = 'akoma_app'
mvn -q -f java/pom.xml compile exec:java
mvn -f java/pom.xml test
```

- **The demo** runs create, read, update and delete for members and class sessions (including a
  virtual class), shows an SQL-injection attempt stored as plain text, and shows the database
  refusing a duplicate email, deleting a member with history, lowering a full class's capacity,
  deleting a booked class and double-booking a trainer. It removes everything it creates.
- **The tests** (37) cover unit behaviour and both DAOs against the seeded database. Each
  integration test runs in a transaction that is rolled back, so the data is never changed.
