-- Proves the schema refuses what the business says must never happen.
-- Each check attempts a forbidden change and passes only if the database refuses it with the
-- named rule we expect; refusal by any other rule, or acceptance, stops the script with FAIL.
-- Runs as the table owner on purpose: the rules hold even for the most privileged login.
-- Everything is rolled back, so the data is unchanged afterwards.
-- Run after 04_seed.sql:
--   psql -U postgres -h localhost -d akoma -f sql/05_rule_checks.sql

\set ON_ERROR_STOP on
SET search_path = studio, public;

BEGIN;
SET LOCAL akoma.staff_name = 'Rule checks';

CREATE FUNCTION pg_temp.expect_rule(check_label text, expected_rule text, violated_rule text)
RETURNS void
LANGUAGE plpgsql
AS $$
BEGIN
  IF violated_rule IS DISTINCT FROM expected_rule THEN
    RAISE EXCEPTION 'FAIL %: expected % to refuse it, but % did', check_label, expected_rule,
      coalesce(violated_rule, 'an unnamed rule');
  END IF;
  RAISE NOTICE 'PASS %: refused by %', check_label, violated_rule;
END;
$$;

\echo 'Capacity: the rule that must never break'

DO $$
DECLARE
  violated text;
BEGIN
  INSERT INTO booking (member_id, session_id)
  SELECT m.member_id, cs.session_id
  FROM member AS m, class_session AS cs
  WHERE m.email = 'adwoa.b@example.com'
    AND cs.starts_at = TIMESTAMPTZ '2025-02-07 12:00';
  RAISE EXCEPTION 'FAIL 1: a ninth booking was accepted into a class of 8';
EXCEPTION
  WHEN check_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('1 book a full class', 'booking_within_session_capacity', violated);
END;
$$;

DO $$
DECLARE
  violated     text;
  full_session integer;
  kwame        integer;
BEGIN
  SELECT cs.session_id INTO full_session
  FROM class_session AS cs
  WHERE cs.starts_at = TIMESTAMPTZ '2025-02-07 12:00';
  SELECT m.member_id INTO kwame FROM member AS m WHERE m.email = 'kwame.o@example.com';

  UPDATE booking SET status = 'CANCELLED', cancelled_at = now()
  WHERE member_id = kwame AND session_id = full_session;
  INSERT INTO booking (member_id, session_id)
  SELECT m.member_id, full_session FROM member AS m WHERE m.email = 'adwoa.b@example.com';
  UPDATE booking SET status = 'BOOKED', cancelled_at = NULL
  WHERE member_id = kwame AND session_id = full_session;
  RAISE EXCEPTION 'FAIL 2: a cancelled booking was re-activated into a full class';
EXCEPTION
  WHEN check_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('2 re-activate into a full class',
                                'booking_within_session_capacity', violated);
END;
$$;

DO $$
DECLARE
  violated text;
BEGIN
  UPDATE class_session SET capacity = 5
  WHERE starts_at = TIMESTAMPTZ '2025-02-07 12:00';
  RAISE EXCEPTION 'FAIL 3: capacity was lowered below the places already booked';
EXCEPTION
  WHEN check_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('3 lower capacity below bookings',
                                'session_capacity_covers_bookings', violated);
END;
$$;

DO $$
DECLARE
  violated text;
BEGIN
  UPDATE class_session SET capacity = 0
  WHERE starts_at = TIMESTAMPTZ '2025-02-28 18:00';
  RAISE EXCEPTION 'FAIL 4: a class was given zero capacity';
EXCEPTION
  WHEN check_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('4 zero capacity', 'class_session_capacity_positive', violated);
END;
$$;

\echo 'Duplicates'

DO $$
DECLARE
  violated text;
BEGIN
  INSERT INTO booking (member_id, session_id)
  SELECT m.member_id, cs.session_id
  FROM member AS m, class_session AS cs
  WHERE m.email = 'kwame.o@example.com'
    AND cs.starts_at = TIMESTAMPTZ '2025-02-04 12:00';
  RAISE EXCEPTION 'FAIL 5: Kwame was booked twice into the same class';
EXCEPTION
  WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('5 same member, same class twice',
                                'booking_one_active_per_member_session', violated);
END;
$$;

DO $$
DECLARE
  violated text;
BEGIN
  INSERT INTO member (full_name, email, phone)
  VALUES ('Kwame Owusu', 'KWAME.O@example.com', '0201234567');
  RAISE EXCEPTION 'FAIL 6: an upper-case copy of an existing email was accepted';
EXCEPTION
  WHEN check_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('6 email in upper case', 'member_email_lowercase', violated);
END;
$$;

DO $$
DECLARE
  violated text;
BEGIN
  INSERT INTO member (full_name, email, phone)
  VALUES ('Kwame Owusu', 'kwame.o@example.com', '0201234567');
  RAISE EXCEPTION 'FAIL 7: a second member with the same email was accepted';
EXCEPTION
  WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('7 duplicate email', 'member_email_unique', violated);
END;
$$;

DO $$
DECLARE
  violated text;
BEGIN
  INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity)
  SELECT ct.class_type_id, t.trainer_id, TIMESTAMPTZ '2025-02-03 07:00', 10
  FROM class_type AS ct, trainer AS t
  WHERE ct.name = 'Spin' AND t.display_name = 'Daniel K.';
  RAISE EXCEPTION 'FAIL 8: a trainer was scheduled into two classes at once';
EXCEPTION
  WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('8 trainer double-booked',
                                'class_session_trainer_not_double_booked', violated);
END;
$$;

\echo 'Virtual classes'

DO $$
DECLARE
  violated text;
BEGIN
  INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity, delivery_mode)
  SELECT ct.class_type_id, t.trainer_id, TIMESTAMPTZ '2025-03-03 07:00', 20, 'VIRTUAL'
  FROM class_type AS ct, trainer AS t
  WHERE ct.name = 'Yoga' AND t.display_name = 'Comfort A.';
  RAISE EXCEPTION 'FAIL 9: a virtual class without a join link was accepted';
EXCEPTION
  WHEN check_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('9 virtual class without a link',
                                'class_session_join_url_iff_virtual', violated);
END;
$$;

DO $$
DECLARE
  violated text;
BEGIN
  INSERT INTO class_session (class_type_id, trainer_id, starts_at, capacity, join_url)
  SELECT ct.class_type_id, t.trainer_id, TIMESTAMPTZ '2025-03-03 07:00', 12,
         'https://meet.example.com/akoma/yoga'
  FROM class_type AS ct, trainer AS t
  WHERE ct.name = 'Yoga' AND t.display_name = 'Comfort A.';
  RAISE EXCEPTION 'FAIL 10: an in-person class with a join link was accepted';
EXCEPTION
  WHEN check_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('10 in-person class with a link',
                                'class_session_join_url_iff_virtual', violated);
END;
$$;

\echo 'History is protected'

DO $$
DECLARE
  violated text;
BEGIN
  INSERT INTO member_plan (member_id, valid_from, plan_id, changed_by_staff_id)
  SELECT m.member_id, DATE '2025-02-10', mp.plan_id, s.staff_id
  FROM member AS m, membership_plan AS mp, staff AS s
  WHERE m.email = 'kwame.o@example.com' AND mp.code = 'CLASS_PACK' AND s.full_name = 'Esi';
  RAISE EXCEPTION 'FAIL 11: two plans starting on the same day were accepted';
EXCEPTION
  WHEN unique_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('11 overlapping plan periods', 'member_plan_pk', violated);
END;
$$;

DO $$
DECLARE
  violated text;
BEGIN
  DELETE FROM class_session WHERE starts_at = TIMESTAMPTZ '2025-02-07 12:00';
  RAISE EXCEPTION 'FAIL 12: a class with bookings was deleted';
EXCEPTION
  -- ON DELETE RESTRICT refuses at once with its own code (23001), unlike the default
  -- NO ACTION, which checks at the end of the statement and raises foreign_key_violation.
  WHEN restrict_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('12 delete a booked class', 'booking_session_fk', violated);
END;
$$;

DO $$
BEGIN
  UPDATE audit_log SET changed_by = 'someone else';
  RAISE EXCEPTION 'FAIL 13: the audit log was edited';
EXCEPTION
  WHEN insufficient_privilege THEN
    RAISE NOTICE 'PASS 13 edit the audit log: refused, it is append-only';
END;
$$;

\echo 'Bad values'

DO $$
DECLARE
  violated text;
BEGIN
  INSERT INTO plan_price (plan_id, valid_from, price_ghs)
  SELECT mp.plan_id, DATE '2025-03-01', -10
  FROM membership_plan AS mp
  WHERE mp.code = 'MONTHLY';
  RAISE EXCEPTION 'FAIL 14: a negative price was accepted';
EXCEPTION
  WHEN check_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('14 negative price', 'plan_price_not_negative', violated);
END;
$$;

DO $$
DECLARE
  violated text;
BEGIN
  INSERT INTO member (full_name, email, phone)
  VALUES ('Test Person', 'test.person@example.com', '244332211');
  RAISE EXCEPTION 'FAIL 15: a phone number without its leading 0 was accepted';
EXCEPTION
  WHEN check_violation THEN
    GET STACKED DIAGNOSTICS violated = CONSTRAINT_NAME;
    PERFORM pg_temp.expect_rule('15 malformed phone', 'member_phone_format', violated);
END;
$$;

ROLLBACK;

\echo 'All 15 rule checks passed. Rolled back: the data is unchanged.'
