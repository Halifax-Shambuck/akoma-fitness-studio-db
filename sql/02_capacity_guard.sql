-- "A class can never be booked past its capacity", enforced by the database itself.
-- A CHECK constraint sees only the row being written, so it cannot count the other bookings
-- of a session; a trigger running inside the booking's own transaction can.
-- Run after 01_schema.sql:
--   psql -U postgres -h localhost -d akoma -f sql/02_capacity_guard.sql

\set ON_ERROR_STOP on
SET search_path = studio, public;

CREATE OR REPLACE FUNCTION enforce_session_capacity()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  session_capacity integer;
  active_bookings  integer;
BEGIN
  IF NEW.status <> 'BOOKED' THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'UPDATE' AND OLD.status = 'BOOKED' AND OLD.session_id = NEW.session_id THEN
    RETURN NEW;
  END IF;

  -- REPEATABLE READ would count from a snapshot taken before a concurrent booking committed,
  -- so two transactions could both take the last place. READ COMMITTED (the default)
  -- re-reads after the lock below, and SERIALIZABLE detects the conflict and aborts one.
  IF current_setting('transaction_isolation') = 'repeatable read' THEN
    RAISE EXCEPTION 'Bookings must run at READ COMMITTED or SERIALIZABLE isolation'
      USING ERRCODE = 'serialization_failure';
  END IF;

  -- Locking the session row makes concurrent bookings for the same class queue up here,
  -- so the count below always includes every booking committed before this one.
  SELECT cs.capacity
    INTO session_capacity
    FROM class_session AS cs
   WHERE cs.session_id = NEW.session_id
     FOR UPDATE;

  SELECT COUNT(*)
    INTO active_bookings
    FROM booking AS b
   WHERE b.session_id = NEW.session_id
     AND b.status = 'BOOKED';

  IF active_bookings >= session_capacity THEN
    RAISE EXCEPTION 'Class session % is full: % of % places booked',
                    NEW.session_id, active_bookings, session_capacity
      USING ERRCODE = 'check_violation',
            CONSTRAINT = 'booking_within_session_capacity';
  END IF;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER booking_within_session_capacity
  BEFORE INSERT OR UPDATE OF status, session_id ON booking
  FOR EACH ROW
  EXECUTE FUNCTION enforce_session_capacity();

-- Without this, lowering a session's capacity below its current bookings would leave the
-- class overbooked through the back door.
CREATE OR REPLACE FUNCTION prevent_capacity_below_bookings()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  active_bookings integer;
BEGIN
  SELECT COUNT(*)
    INTO active_bookings
    FROM booking AS b
   WHERE b.session_id = NEW.session_id
     AND b.status = 'BOOKED';

  IF NEW.capacity < active_bookings THEN
    RAISE EXCEPTION 'Class session % already has % bookings; capacity cannot drop to %',
                    NEW.session_id, active_bookings, NEW.capacity
      USING ERRCODE = 'check_violation',
            CONSTRAINT = 'session_capacity_covers_bookings';
  END IF;

  RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER session_capacity_covers_bookings
  BEFORE UPDATE OF capacity ON class_session
  FOR EACH ROW
  EXECUTE FUNCTION prevent_capacity_below_bookings();
