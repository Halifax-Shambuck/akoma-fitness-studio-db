-- Seed: move the raw exports from staging into the clean schema.
-- Requires a fresh schema (01 to 03) and the staging tables from 00_explore_raw.sql.
-- Bookings are inserted one at a time in booking order and the schema's own rules decide what
-- is refused (the overbooking, the duplicate); every refusal is recorded with its reason.
-- Run:
--   psql -U postgres -h localhost -d akoma -f sql/04_seed.sql

\set ON_ERROR_STOP on
SET search_path = studio, public;

BEGIN;

-- The audit trail records who loaded the history: the import, not the staff named in it.
SET LOCAL akoma.staff_name = 'Data import';

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM member) THEN
    RAISE EXCEPTION 'studio already holds data: rebuild with 01 to 03 before seeding';
  END IF;
END;
$$;

INSERT INTO staff (full_name, role)
VALUES ('Data import', 'SYSTEM'),
       ('Owner', 'OWNER'),
       ('Esi', 'FRONT_DESK');

-- "per month" / "per 10 classes" / "per class" split into unit and quantity (1NF).
-- An unrecognised billing text yields NULL and fails NOT NULL instead of being guessed.
INSERT INTO membership_plan (code, billing_unit, units_included)
SELECT p.plan,
       CASE
         WHEN p.billing ~ 'month' THEN 'MONTH'
         WHEN p.billing ~ 'class' THEN 'CLASS'
       END,
       COALESCE(substring(p.billing FROM '[0-9]+')::integer, 1)
FROM staging.plans AS p;

INSERT INTO plan_price (plan_id, valid_from, price_ghs)
SELECT mp.plan_id, DATE '2025-01-01', p.price_ghs::numeric
FROM staging.plans AS p
JOIN membership_plan AS mp ON mp.code = p.plan;

-- One member per email, compared case-insensitively (KWAME.O and kwame.o are one person).
INSERT INTO member (full_name, email, phone, registered_at)
SELECT DISTINCT ON (lower(cb.member_email))
       cb.member_name, lower(cb.member_email), cb.member_phone, TIMESTAMPTZ '2025-01-01 00:00'
FROM staging.class_bookings AS cb
ORDER BY lower(cb.member_email), cb.booking_id::integer;

-- Seeded test row (ambiguity log #21): a member who has never booked, so Q3 can prove it
-- keeps members with no activity. A bookings export cannot contain such a person.
INSERT INTO member (full_name, email, phone, registered_at)
VALUES ('Adwoa Boakye', 'adwoa.b@example.com', '0240000001', TIMESTAMPTZ '2025-02-20 10:00');

-- Starting plan on 2025-01-01: the old plan of a member's first recorded change, otherwise
-- the plan the export shows. LEFT JOINs make a missing lookup produce NULL and fail NOT NULL
-- loudly; an inner join would silently drop the row.
WITH current_plan AS (
  SELECT DISTINCT lower(cb.member_email) AS email, cb.current_plan
  FROM staging.class_bookings AS cb
),
first_change AS (
  SELECT DISTINCT ON (lower(pc.member_email))
         lower(pc.member_email) AS email, pc.old_plan
  FROM staging.plan_changes AS pc
  ORDER BY lower(pc.member_email), pc.changed_on::date
)
INSERT INTO member_plan (member_id, valid_from, plan_id, changed_by_staff_id)
SELECT m.member_id, DATE '2025-01-01', mp.plan_id, importer.staff_id
FROM member AS m
JOIN current_plan AS cp ON cp.email = m.email
LEFT JOIN first_change AS fc ON fc.email = m.email
LEFT JOIN membership_plan AS mp ON mp.code = COALESCE(fc.old_plan, cp.current_plan)
LEFT JOIN staff AS importer ON importer.full_name = 'Data import';

INSERT INTO member_plan (member_id, valid_from, plan_id, changed_by_staff_id)
SELECT m.member_id, pc.changed_on::date, mp.plan_id, changer.staff_id
FROM staging.plan_changes AS pc
LEFT JOIN member AS m ON m.email = lower(pc.member_email)
LEFT JOIN membership_plan AS mp ON mp.code = pc.new_plan
LEFT JOIN staff AS changer ON changer.full_name = CASE pc.changed_by
                                                    WHEN 'Owner' THEN 'Owner'
                                                    WHEN 'Front desk (Esi)' THEN 'Esi'
                                                  END;

INSERT INTO member_plan (member_id, valid_from, plan_id, changed_by_staff_id)
SELECT m.member_id, DATE '2025-02-20', mp.plan_id, desk.staff_id
FROM member AS m
LEFT JOIN membership_plan AS mp ON mp.code = 'PAY_AS_YOU_GO'
LEFT JOIN staff AS desk ON desk.full_name = 'Esi'
WHERE m.email = 'adwoa.b@example.com';

-- A note repeated on every booking row becomes one note on the member.
INSERT INTO member_note (member_id, note_text, recorded_at, recorded_by_staff_id)
SELECT DISTINCT m.member_id, btrim(cb.member_notes), TIMESTAMPTZ '2025-01-01 00:00',
       importer.staff_id
FROM staging.class_bookings AS cb
JOIN member AS m ON m.email = lower(cb.member_email)
LEFT JOIN staff AS importer ON importer.full_name = 'Data import'
WHERE btrim(coalesce(cb.member_notes, '')) <> '';

INSERT INTO trainer (display_name)
SELECT DISTINCT cb.trainer
FROM staging.class_bookings AS cb;

INSERT INTO class_type (name)
SELECT DISTINCT cb.class_name
FROM staging.class_bookings AS cb;

-- One session per class, trainer and start time. If the export disagreed with itself about a
-- session's capacity, two rows would appear here and UNIQUE (trainer_id, starts_at) would fail.
INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity)
SELECT DISTINCT ct.class_type_id,
       t.trainer_id,
       cb.class_datetime::timestamp AT TIME ZONE 'Africa/Accra',
       cb.class_capacity::integer
FROM staging.class_bookings AS cb
JOIN class_type AS ct ON ct.name = cb.class_name
JOIN trainer AS t ON t.display_name = cb.trainer;

-- Seeded test row (ambiguity log #21): a virtual class nobody booked, so Q1 can prove it keeps
-- unbooked sessions; it also exercises the virtual-class columns.
INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity, delivery_mode, join_url)
SELECT ct.class_type_id, t.trainer_id, TIMESTAMPTZ '2025-02-28 18:00', 15, 'VIRTUAL',
       'https://meet.example.com/akoma/yoga-2025-02-28'
FROM class_type AS ct, trainer AS t
WHERE ct.name = 'Yoga' AND t.display_name = 'Comfort A.';

DROP TABLE IF EXISTS staging.rejected_booking;
CREATE TABLE staging.rejected_booking (
  source_booking_id integer PRIMARY KEY,
  reason            text NOT NULL
);

-- Each insert runs in its own sub-transaction: a booking the rules refuse is rolled back and
-- recorded for the front desk, and the load continues. Only the two expected refusals
-- (duplicate place, full class) are caught; any other error stops the whole seed.
DO $$
DECLARE
  source_row   record;
  loaded       integer := 0;
  source_total integer;
BEGIN
  FOR source_row IN
    SELECT cb.booking_id::integer AS source_booking_id, m.member_id, cs.session_id, cs.starts_at
    FROM staging.class_bookings AS cb
    JOIN member AS m ON m.email = lower(cb.member_email)
    JOIN class_type AS ct ON ct.name = cb.class_name
    JOIN trainer AS t ON t.display_name = cb.trainer
    JOIN class_session AS cs
      ON cs.class_type_id = ct.class_type_id
     AND cs.trainer_id = t.trainer_id
     AND cs.starts_at = cb.class_datetime::timestamp AT TIME ZONE 'Africa/Accra'
    ORDER BY cb.booking_id::integer
  LOOP
    BEGIN
      INSERT INTO booking (member_id, session_id, booked_at)
      VALUES (source_row.member_id, source_row.session_id, source_row.starts_at);
      loaded := loaded + 1;
    EXCEPTION
      WHEN unique_violation OR check_violation THEN
        INSERT INTO staging.rejected_booking (source_booking_id, reason)
        VALUES (source_row.source_booking_id, SQLERRM);
    END;
  END LOOP;

  SELECT COUNT(*) INTO source_total FROM staging.class_bookings;
  IF loaded + (SELECT COUNT(*) FROM staging.rejected_booking) <> source_total THEN
    RAISE EXCEPTION 'Booking rows went missing: % in the export, % loaded, % rejected',
      source_total, loaded, (SELECT COUNT(*) FROM staging.rejected_booking);
  END IF;
END;
$$;

COMMIT;

\echo 'Rows per table'
SELECT 'staff' AS table_name, COUNT(*) AS row_count FROM staff
UNION ALL SELECT 'member', COUNT(*) FROM member
UNION ALL SELECT 'membership_plan', COUNT(*) FROM membership_plan
UNION ALL SELECT 'plan_price', COUNT(*) FROM plan_price
UNION ALL SELECT 'member_plan', COUNT(*) FROM member_plan
UNION ALL SELECT 'member_note', COUNT(*) FROM member_note
UNION ALL SELECT 'trainer', COUNT(*) FROM trainer
UNION ALL SELECT 'class_type', COUNT(*) FROM class_type
UNION ALL SELECT 'class_session', COUNT(*) FROM class_session
UNION ALL SELECT 'booking', COUNT(*) FROM booking
UNION ALL SELECT 'audit_log', COUNT(*) FROM audit_log;

\echo 'Export bookings the database refused (for the front desk to resolve)'
SELECT rb.source_booking_id, rb.reason
FROM staging.rejected_booking AS rb
ORDER BY rb.source_booking_id;

\echo 'Check: each member''s latest plan matches the plan the export shows (expect 0 rows)'
SELECT m.email, latest.code AS latest_plan_in_history, cp.current_plan AS plan_in_export
FROM member AS m
JOIN (SELECT DISTINCT lower(cb.member_email) AS email, cb.current_plan
      FROM staging.class_bookings AS cb) AS cp ON cp.email = m.email
JOIN LATERAL (
  SELECT mp.code
  FROM member_plan AS hist
  JOIN membership_plan AS mp ON mp.plan_id = hist.plan_id
  WHERE hist.member_id = m.member_id
  ORDER BY hist.valid_from DESC
  LIMIT 1
) AS latest ON true
WHERE latest.code <> cp.current_plan;
