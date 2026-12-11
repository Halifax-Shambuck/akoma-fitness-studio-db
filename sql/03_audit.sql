-- Audit trail: "when a price or a booking is changed, who changed it and when".
-- Every insert, update and delete on prices, plan history and bookings writes one row here,
-- with the full old and new row as jsonb, so a dispute can be reconstructed exactly.
-- Also grants the application role (akoma_app) only what the application needs.
-- Run after 02_capacity_guard.sql:
--   psql -U postgres -h localhost -d akoma -f sql/03_audit.sql

\set ON_ERROR_STOP on
SET search_path = studio, public;

CREATE TABLE audit_log (
  audit_id   bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  table_name text        NOT NULL,
  operation  text        NOT NULL,
  changed_at timestamptz NOT NULL DEFAULT now(),
  changed_by text        NOT NULL,
  old_values jsonb,
  new_values jsonb,
  CONSTRAINT audit_log_operation_valid CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE')),
  CONSTRAINT audit_log_values_match_operation CHECK (
    (operation = 'INSERT' AND old_values IS NULL AND new_values IS NOT NULL)
    OR (operation = 'UPDATE' AND old_values IS NOT NULL AND new_values IS NOT NULL)
    OR (operation = 'DELETE' AND old_values IS NOT NULL AND new_values IS NULL)
  )
);

-- SECURITY DEFINER lets the trigger write the log even though akoma_app itself may not.
-- The fixed search_path stops a caller from hijacking the function with look-alike objects.
-- The staff member comes from the session setting akoma.staff_name, which the application
-- sets per transaction; without it, the database login is recorded instead.
CREATE OR REPLACE FUNCTION record_audit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = studio, pg_temp
AS $$
BEGIN
  INSERT INTO audit_log (table_name, operation, changed_by, old_values, new_values)
  VALUES (
    TG_TABLE_NAME,
    TG_OP,
    COALESCE(NULLIF(current_setting('akoma.staff_name', true), ''), session_user),
    CASE WHEN TG_OP IN ('UPDATE', 'DELETE') THEN to_jsonb(OLD) END,
    CASE WHEN TG_OP IN ('INSERT', 'UPDATE') THEN to_jsonb(NEW) END
  );
  RETURN NULL;
END;
$$;

CREATE OR REPLACE TRIGGER plan_price_audit
  AFTER INSERT OR UPDATE OR DELETE ON plan_price
  FOR EACH ROW EXECUTE FUNCTION record_audit();

CREATE OR REPLACE TRIGGER member_plan_audit
  AFTER INSERT OR UPDATE OR DELETE ON member_plan
  FOR EACH ROW EXECUTE FUNCTION record_audit();

CREATE OR REPLACE TRIGGER booking_audit
  AFTER INSERT OR UPDATE OR DELETE ON booking
  FOR EACH ROW EXECUTE FUNCTION record_audit();

-- An audit trail that can be edited proves nothing, so the log is append-only for everyone,
-- the table owner included.
CREATE OR REPLACE FUNCTION reject_audit_change()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
  RAISE EXCEPTION 'audit_log is append-only: % is not allowed', TG_OP
    USING ERRCODE = 'insufficient_privilege';
END;
$$;

CREATE OR REPLACE TRIGGER audit_log_append_only
  BEFORE UPDATE OR DELETE ON audit_log
  FOR EACH ROW EXECUTE FUNCTION reject_audit_change();

-- Least privilege for the application login (created once per server, see README):
-- reference data is read-only, history tables are append-only, the audit log is read-only,
-- and only members, sessions and notes can be deleted.
REVOKE ALL ON SCHEMA studio FROM PUBLIC;
GRANT USAGE ON SCHEMA studio TO akoma_app;

GRANT SELECT ON ALL TABLES IN SCHEMA studio TO akoma_app;
GRANT INSERT, UPDATE, DELETE ON member, class_session, member_note TO akoma_app;
GRANT INSERT, UPDATE ON booking TO akoma_app;
GRANT INSERT ON plan_price, member_plan TO akoma_app;
