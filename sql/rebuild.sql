-- Rebuilds the whole database from the CSV exports, in order, then proves the rules.
-- Run from the repository root (the CSV paths in 00 are relative to it):
--   psql -U postgres -h localhost -d akoma -f sql/rebuild.sql
-- Stops at the first error.

\set ON_ERROR_STOP on

\echo '== 00 raw exports into the staging (scratch) schema'
\ir 00_explore_raw.sql
\echo '== 01 schema'
\ir 01_schema.sql
\echo '== 02 capacity guard'
\ir 02_capacity_guard.sql
\echo '== 03 audit trail and application grants'
\ir 03_audit.sql
\echo '== 04 seed'
\ir 04_seed.sql
\echo '== 07 improvement: availability view and index'
\ir 07_improvement.sql
\echo '== 05 rule checks'
\ir 05_rule_checks.sql
\echo '== Rebuild complete. Business questions: psql ... -f sql/06_business_queries.sql'
