-- Answers to BUSINESS_QUESTIONS.md. Today is 2025-02-28, so "last month" is February 2025.
-- Dates and people are fixed literals here so the answers are reproducible; the Java layer
-- passes such values as PreparedStatement parameters, never by pasting them into SQL.
-- Run after 04_seed.sql:
--   psql -U postgres -h localhost -d akoma -f sql/06_business_queries.sql

\set ON_ERROR_STOP on
SET search_path = studio, public;

\echo 'Q1. How full was each class last month?'
-- Q1: every February session with places booked against capacity as a percentage, unbooked sessions included.
SELECT ct.name                                             AS class_name,
       t.display_name                                      AS trainer,
       cs.starts_at,
       cs.delivery_mode,
       cs.capacity,
       COUNT(b.booking_id)                                 AS places_booked,
       ROUND(100.0 * COUNT(b.booking_id) / cs.capacity, 1) AS percent_full
FROM class_session AS cs
JOIN class_type AS ct ON ct.class_type_id = cs.class_type_id
JOIN trainer AS t ON t.trainer_id = cs.trainer_id
LEFT JOIN booking AS b
       ON b.session_id = cs.session_id
      AND b.status = 'BOOKED'
WHERE cs.starts_at >= TIMESTAMPTZ '2025-02-01 00:00'
  AND cs.starts_at <  TIMESTAMPTZ '2025-03-01 00:00'
GROUP BY cs.session_id, ct.name, t.display_name
ORDER BY cs.starts_at;

\echo 'Q2. Which trainers are the most booked?'
-- Q2: trainers ranked by places booked in their February sessions, trainers with none included as 0.
SELECT RANK() OVER (ORDER BY COUNT(b.booking_id) DESC) AS booking_rank,
       t.display_name                                  AS trainer,
       COUNT(b.booking_id)                             AS february_bookings,
       COUNT(DISTINCT cs.session_id)                   AS february_sessions
FROM trainer AS t
LEFT JOIN class_session AS cs
       ON cs.trainer_id = t.trainer_id
      AND cs.starts_at >= TIMESTAMPTZ '2025-02-01 00:00'
      AND cs.starts_at <  TIMESTAMPTZ '2025-03-01 00:00'
LEFT JOIN booking AS b
       ON b.session_id = cs.session_id
      AND b.status = 'BOOKED'
GROUP BY t.trainer_id, t.display_name
ORDER BY booking_rank, trainer;

\echo 'Q3. Which members have quietly stopped coming?'
-- Q3: members with no booked class in the 30 days to 2025-02-28 (from 2025-01-29), never-booked members included.
SELECT m.full_name,
       m.email,
       (SELECT MAX(cs.starts_at)
        FROM booking AS b
        JOIN class_session AS cs ON cs.session_id = b.session_id
        WHERE b.member_id = m.member_id
          AND b.status = 'BOOKED') AS last_class_ever
FROM member AS m
WHERE NOT EXISTS (
  SELECT 1
  FROM booking AS b
  JOIN class_session AS cs ON cs.session_id = b.session_id
  WHERE b.member_id = m.member_id
    AND b.status = 'BOOKED'
    AND cs.starts_at >= TIMESTAMPTZ '2025-01-29 00:00'
    AND cs.starts_at <  TIMESTAMPTZ '2025-03-01 00:00'
)
ORDER BY last_class_ever NULLS FIRST, m.full_name;

\echo 'Q4. Kwame Owusu''s booking history, for a disputed charge'
-- Q4: every booking Kwame made, with class, time, status and the plan (and its price) in force on the day he booked.
SELECT b.booking_id,
       ct.name              AS class_name,
       t.display_name       AS trainer,
       cs.starts_at         AS class_time,
       b.booked_at,
       b.status,
       plan_then.code       AS plan_when_booked,
       price_then.price_ghs AS plan_price_when_booked
FROM member AS m
JOIN booking AS b ON b.member_id = m.member_id
JOIN class_session AS cs ON cs.session_id = b.session_id
JOIN class_type AS ct ON ct.class_type_id = cs.class_type_id
JOIN trainer AS t ON t.trainer_id = cs.trainer_id
LEFT JOIN LATERAL (
  SELECT hist.plan_id, mp.code
  FROM member_plan AS hist
  JOIN membership_plan AS mp ON mp.plan_id = hist.plan_id
  WHERE hist.member_id = m.member_id
    AND hist.valid_from <= b.booked_at::date
  ORDER BY hist.valid_from DESC
  LIMIT 1
) AS plan_then ON true
LEFT JOIN LATERAL (
  SELECT pp.price_ghs
  FROM plan_price AS pp
  WHERE pp.plan_id = plan_then.plan_id
    AND pp.valid_from <= b.booked_at::date
  ORDER BY pp.valid_from DESC
  LIMIT 1
) AS price_then ON true
WHERE m.email = 'kwame.o@example.com'
ORDER BY cs.starts_at;

\echo 'Q5. Which plan was Yaa Boateng on, on 2025-02-01?'
-- Q5: the plan period in force for Yaa on 2025-02-01: the latest one starting on or before that date.
SELECT m.full_name,
       DATE '2025-02-01' AS on_date,
       mp.code           AS plan,
       hist.valid_from   AS on_plan_since,
       s.full_name       AS recorded_by
FROM member AS m
JOIN member_plan AS hist ON hist.member_id = m.member_id
JOIN membership_plan AS mp ON mp.plan_id = hist.plan_id
JOIN staff AS s ON s.staff_id = hist.changed_by_staff_id
WHERE m.email = 'yaa.b@example.com'
  AND hist.valid_from <= DATE '2025-02-01'
ORDER BY hist.valid_from DESC
LIMIT 1;
