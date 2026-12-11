-- Exploration: load the spreadsheet exports exactly as they are, then measure what is wrong
-- with keeping the data this way. Every column is text on purpose, so dirty values load
-- instead of failing and we can see them.
-- Run from the repository root:
--   psql -U postgres -h localhost -d akoma -f sql/00_explore_raw.sql

\set ON_ERROR_STOP on

DROP SCHEMA IF EXISTS staging CASCADE;
CREATE SCHEMA staging;

CREATE TABLE staging.class_bookings (
  booking_id     text,
  member_name    text,
  member_email   text,
  member_phone   text,
  current_plan   text,
  class_name     text,
  trainer        text,
  class_capacity text,
  class_datetime text,
  member_notes   text
);

CREATE TABLE staging.plans (
  plan      text,
  price_ghs text,
  billing   text
);

CREATE TABLE staging.plan_changes (
  member_email text,
  old_plan     text,
  new_plan     text,
  changed_on   text,
  changed_by   text
);

\copy staging.class_bookings FROM 'data/class_bookings.csv' WITH (FORMAT csv, HEADER true)
\copy staging.plans FROM 'data/plans.csv' WITH (FORMAT csv, HEADER true)
\copy staging.plan_changes FROM 'data/plan_changes.csv' WITH (FORMAT csv, HEADER true)

\echo '1. Rows loaded per file'
SELECT 'class_bookings' AS source_file, COUNT(*) AS row_count FROM staging.class_bookings
UNION ALL
SELECT 'plans', COUNT(*) FROM staging.plans
UNION ALL
SELECT 'plan_changes', COUNT(*) FROM staging.plan_changes;

\echo '2. Sessions booked past capacity (the rule that must never break)'
SELECT cb.class_name,
       cb.class_datetime,
       cb.class_capacity::int AS capacity,
       COUNT(*)               AS bookings
FROM staging.class_bookings AS cb
GROUP BY cb.class_name, cb.class_datetime, cb.class_capacity
HAVING COUNT(*) > cb.class_capacity::int;

\echo '3. Same member booked into the same session more than once'
SELECT LOWER(cb.member_email)        AS member_email,
       cb.class_name,
       cb.class_datetime,
       STRING_AGG(cb.booking_id, ', ') AS booking_ids
FROM staging.class_bookings AS cb
GROUP BY LOWER(cb.member_email), cb.class_name, cb.class_datetime
HAVING COUNT(*) > 1;

\echo '4. One person, several spellings of the same email'
SELECT LOWER(cb.member_email)                         AS normalised_email,
       STRING_AGG(DISTINCT cb.member_email, ' | ')    AS spellings
FROM staging.class_bookings AS cb
GROUP BY LOWER(cb.member_email)
HAVING COUNT(DISTINCT cb.member_email) > 1;

\echo '5. Member facts repeated on every booking row (update anomaly risk)'
SELECT LOWER(cb.member_email)              AS member_email,
       COUNT(*)                            AS rows_repeating_member,
       COUNT(DISTINCT cb.member_name)      AS name_versions,
       COUNT(DISTINCT cb.member_phone)     AS phone_versions,
       COUNT(DISTINCT cb.member_notes)     AS note_versions
FROM staging.class_bookings AS cb
GROUP BY LOWER(cb.member_email)
ORDER BY rows_repeating_member DESC;

\echo '6. Class facts repeated per row: trainer and capacity per class name'
SELECT cb.class_name,
       STRING_AGG(DISTINCT cb.trainer, ', ')        AS trainers,
       STRING_AGG(DISTINCT cb.class_capacity, ', ') AS capacities,
       COUNT(DISTINCT cb.class_datetime)            AS sessions,
       COUNT(*)                                     AS booking_rows
FROM staging.class_bookings AS cb
GROUP BY cb.class_name
ORDER BY cb.class_name;

\echo '7. Plan history lost: bookings show today''s plan even before the plan changed'
SELECT cb.booking_id,
       cb.member_name,
       cb.class_datetime,
       cb.current_plan AS plan_shown_in_export,
       pc.old_plan     AS plan_actually_held,
       pc.changed_on
FROM staging.class_bookings AS cb
JOIN staging.plan_changes AS pc
  ON LOWER(pc.member_email) = LOWER(cb.member_email)
WHERE cb.class_datetime::timestamp < pc.changed_on::date
ORDER BY cb.member_name, cb.class_datetime;

\echo '8. Billing packs two facts (unit and quantity) into one cell'
SELECT p.plan, p.price_ghs, p.billing
FROM staging.plans AS p;

\echo '9. Who changed plans (people the audit trail must name)'
SELECT DISTINCT pc.changed_by
FROM staging.plan_changes AS pc;

\echo '10. Last visit per member, today = 2025-02-28 (input for "stopped coming")'
SELECT LOWER(cb.member_email)              AS member_email,
       MAX(cb.class_datetime::timestamp)   AS last_class
FROM staging.class_bookings AS cb
GROUP BY LOWER(cb.member_email)
ORDER BY last_class;
