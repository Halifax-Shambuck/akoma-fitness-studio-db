-- Improvement beyond the brief: "places left" for the front desk, kept fast as bookings grow.
--
-- 1. v_session_availability: every class with places booked, places left and whether it is
--    full, so staff can see availability before taking a booking instead of discovering a full
--    class when the database refuses it, and the owner can spot classes to add or promote.
-- 2. booking_active_by_session: an index on active bookings per class. The capacity trigger
--    counts a class's active bookings on every booking, while holding that class's row lock;
--    without this index the count reads the whole booking table, so it slows down as history
--    grows and every other booking for that class queues behind it. The existing unique index
--    (member_id, session_id) leads with member_id: PostgreSQL 18+ can only use it for a
--    session by skip-scanning once per distinct member, which grows with the member list
--    (older versions cannot use it at all). This index finds a class's bookings in one search.
--
-- The second half proves it with EXPLAIN ANALYZE on generated volume (600 members, 1,000
-- classes, 12,000 bookings) and rolls all of that back.
-- Run after 04_seed.sql:
--   psql -U postgres -h localhost -d akoma -f sql/07_improvement.sql

\set ON_ERROR_STOP on
SET search_path = studio, public;

CREATE INDEX IF NOT EXISTS booking_active_by_session
  ON booking (session_id)
  WHERE status = 'BOOKED';

CREATE OR REPLACE VIEW v_session_availability AS
SELECT cs.session_id,
       ct.name                           AS class_name,
       t.display_name                    AS trainer,
       cs.starts_at,
       cs.delivery_mode,
       cs.capacity,
       COUNT(b.booking_id)               AS places_booked,
       cs.capacity - COUNT(b.booking_id) AS places_left,
       COUNT(b.booking_id) >= cs.capacity AS is_full
FROM class_session AS cs
JOIN class_type AS ct ON ct.class_type_id = cs.class_type_id
JOIN trainer AS t ON t.trainer_id = cs.trainer_id
LEFT JOIN booking AS b
       ON b.session_id = cs.session_id
      AND b.status = 'BOOKED'
GROUP BY cs.session_id, ct.name, t.display_name;

GRANT SELECT ON v_session_availability TO akoma_app;

\echo 'Front desk view: classes from 2025-02-24 with places left'
SELECT class_name, trainer, starts_at, delivery_mode, capacity, places_booked, places_left, is_full
FROM v_session_availability
WHERE starts_at >= TIMESTAMPTZ '2025-02-24 00:00'
ORDER BY starts_at;

\echo 'Evidence: the capacity check with and without the index, on a year of classes'
BEGIN;
SET LOCAL akoma.staff_name = 'Index evidence';

-- A realistic year: 600 members and one Yoga class every hour for 1,000 hours, each class
-- booked by 12 members, so about 12,000 bookings. Every insert still goes through the
-- capacity trigger and the audit trigger.
INSERT INTO member (full_name, email, phone)
SELECT 'Generated member ' || member_number,
       'generated.' || member_number || '@example.com',
       '0200' || lpad(member_number::text, 6, '0')
FROM generate_series(1, 600) AS member_number;

INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity)
SELECT ct.class_type_id, t.trainer_id,
       TIMESTAMPTZ '2026-01-01 06:00' + make_interval(hours => hour_offset), 20
FROM class_type AS ct
CROSS JOIN trainer AS t
CROSS JOIN generate_series(1, 1000) AS hour_offset
WHERE ct.name = 'Yoga' AND t.display_name = 'Comfort A.';

INSERT INTO booking (member_id, session_id)
SELECT generated_member.member_id, generated_class.session_id
FROM (SELECT m.member_id, row_number() OVER (ORDER BY m.member_id) AS member_number
      FROM member AS m
      WHERE m.email LIKE 'generated.%') AS generated_member
JOIN (SELECT cs.session_id, row_number() OVER (ORDER BY cs.session_id) AS class_number
      FROM class_session AS cs
      WHERE cs.starts_at >= TIMESTAMPTZ '2026-01-01 00:00') AS generated_class
  ON generated_member.member_number % 50 = generated_class.class_number % 50;

DROP INDEX booking_active_by_session;
ANALYZE booking;

\echo 'Without the index: the whole booking table is read to count one class'
EXPLAIN ANALYZE
SELECT COUNT(*)
FROM booking
WHERE session_id = (SELECT MAX(session_id) FROM class_session)
  AND status = 'BOOKED';

CREATE INDEX booking_active_by_session
  ON booking (session_id)
  WHERE status = 'BOOKED';
ANALYZE booking;

\echo 'With the index: only that class''s bookings are read'
EXPLAIN ANALYZE
SELECT COUNT(*)
FROM booking
WHERE session_id = (SELECT MAX(session_id) FROM class_session)
  AND status = 'BOOKED';

ROLLBACK;

\echo 'Evidence rolled back: the generated classes are gone and the index is still in place.'
