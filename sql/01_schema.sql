-- Physical schema for Akoma Fitness Studio, in third normal form.
-- Rebuilds the studio schema from nothing, so it is safe to re-run during development.
-- Run from the repository root:
--   psql -U postgres -h localhost -d akoma -f sql/01_schema.sql

\set ON_ERROR_STOP on

-- The studio is in Ghana: timestamps display in local time, and unqualified names
-- resolve to the studio schema for every future connection to this database.
ALTER DATABASE :"DBNAME" SET timezone = 'Africa/Accra';
ALTER DATABASE :"DBNAME" SET search_path = studio, public;

DROP SCHEMA IF EXISTS studio CASCADE;
CREATE SCHEMA studio;
SET search_path = studio, public;

CREATE TABLE staff (
  staff_id  integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  full_name text NOT NULL,
  role      text NOT NULL,
  CONSTRAINT staff_full_name_unique UNIQUE (full_name),
  CONSTRAINT staff_full_name_not_blank CHECK (btrim(full_name) <> ''),
  CONSTRAINT staff_role_valid CHECK (role IN ('OWNER', 'FRONT_DESK', 'SYSTEM'))
);

CREATE TABLE member (
  member_id     integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  full_name     text        NOT NULL,
  email         text        NOT NULL,
  phone         text        NOT NULL,
  registered_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT member_email_unique UNIQUE (email),
  -- Stored lowercase so that KWAME.O@example.com and kwame.o@example.com collide on UNIQUE.
  CONSTRAINT member_email_lowercase CHECK (email = lower(email)),
  CONSTRAINT member_email_format CHECK (email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  CONSTRAINT member_full_name_not_blank CHECK (btrim(full_name) <> ''),
  -- Ghanaian local format: a leading 0 then 9 digits, kept as text so the 0 survives.
  CONSTRAINT member_phone_format CHECK (phone ~ '^0[0-9]{9}$')
);

CREATE TABLE membership_plan (
  plan_id        integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  code           text    NOT NULL,
  billing_unit   text    NOT NULL,
  units_included integer NOT NULL,
  CONSTRAINT membership_plan_code_unique UNIQUE (code),
  CONSTRAINT membership_plan_code_format CHECK (code ~ '^[A-Z_]+$'),
  CONSTRAINT membership_plan_billing_unit_valid CHECK (billing_unit IN ('MONTH', 'CLASS')),
  CONSTRAINT membership_plan_units_positive CHECK (units_included > 0)
);

-- A price change adds a row; the price on date D is the latest valid_from on or before D.
CREATE TABLE plan_price (
  plan_id    integer       NOT NULL,
  valid_from date          NOT NULL,
  price_ghs  numeric(10,2) NOT NULL,
  CONSTRAINT plan_price_pk PRIMARY KEY (plan_id, valid_from),
  CONSTRAINT plan_price_plan_fk FOREIGN KEY (plan_id)
    REFERENCES membership_plan (plan_id) ON DELETE RESTRICT,
  CONSTRAINT plan_price_not_negative CHECK (price_ghs >= 0)
);

-- A plan change adds a row; the plan on date D is the latest valid_from on or before D.
-- The primary key makes two plan periods starting on the same day impossible.
CREATE TABLE member_plan (
  member_id           integer NOT NULL,
  valid_from          date    NOT NULL,
  plan_id             integer NOT NULL,
  changed_by_staff_id integer NOT NULL,
  CONSTRAINT member_plan_pk PRIMARY KEY (member_id, valid_from),
  CONSTRAINT member_plan_member_fk FOREIGN KEY (member_id)
    REFERENCES member (member_id) ON DELETE RESTRICT,
  CONSTRAINT member_plan_plan_fk FOREIGN KEY (plan_id)
    REFERENCES membership_plan (plan_id) ON DELETE RESTRICT,
  CONSTRAINT member_plan_staff_fk FOREIGN KEY (changed_by_staff_id)
    REFERENCES staff (staff_id) ON DELETE RESTRICT
);

CREATE TABLE trainer (
  trainer_id   integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  display_name text NOT NULL,
  CONSTRAINT trainer_display_name_unique UNIQUE (display_name),
  CONSTRAINT trainer_display_name_not_blank CHECK (btrim(display_name) <> '')
);

CREATE TABLE class_type (
  class_type_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  name          text NOT NULL,
  CONSTRAINT class_type_name_unique UNIQUE (name),
  CONSTRAINT class_type_name_not_blank CHECK (btrim(name) <> '')
);

CREATE TABLE class_session (
  session_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  class_type_id integer     NOT NULL,
  trainer_id    integer     NOT NULL,
  starts_at     timestamptz NOT NULL,
  capacity      integer     NOT NULL,
  delivery_mode text        NOT NULL DEFAULT 'IN_PERSON',
  join_url      text,
  CONSTRAINT class_session_class_type_fk FOREIGN KEY (class_type_id)
    REFERENCES class_type (class_type_id) ON DELETE RESTRICT,
  CONSTRAINT class_session_trainer_fk FOREIGN KEY (trainer_id)
    REFERENCES trainer (trainer_id) ON DELETE RESTRICT,
  CONSTRAINT class_session_trainer_not_double_booked UNIQUE (trainer_id, starts_at),
  CONSTRAINT class_session_capacity_positive CHECK (capacity > 0),
  CONSTRAINT class_session_delivery_mode_valid CHECK (delivery_mode IN ('IN_PERSON', 'VIRTUAL')),
  -- Both sides are always TRUE or FALSE, never NULL, so this cannot be bypassed with NULLs.
  CONSTRAINT class_session_join_url_iff_virtual
    CHECK ((delivery_mode = 'VIRTUAL') = (join_url IS NOT NULL)),
  CONSTRAINT class_session_join_url_https CHECK (join_url ~ '^https://')
);

-- Bookings are cancelled, never deleted, so a disputed booking can always be reconstructed.
CREATE TABLE booking (
  booking_id   integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  member_id    integer     NOT NULL,
  session_id   integer     NOT NULL,
  booked_at    timestamptz NOT NULL DEFAULT now(),
  status       text        NOT NULL DEFAULT 'BOOKED',
  cancelled_at timestamptz,
  CONSTRAINT booking_member_fk FOREIGN KEY (member_id)
    REFERENCES member (member_id) ON DELETE RESTRICT,
  CONSTRAINT booking_session_fk FOREIGN KEY (session_id)
    REFERENCES class_session (session_id) ON DELETE RESTRICT,
  CONSTRAINT booking_status_valid CHECK (status IN ('BOOKED', 'CANCELLED')),
  CONSTRAINT booking_cancelled_at_iff_cancelled
    CHECK ((status = 'CANCELLED') = (cancelled_at IS NOT NULL)),
  CONSTRAINT booking_cancelled_after_booked CHECK (cancelled_at >= booked_at)
);

-- Partial unique index: one active place per member per session, while still allowing
-- a member to cancel and book the same session again.
CREATE UNIQUE INDEX booking_one_active_per_member_session
  ON booking (member_id, session_id)
  WHERE status = 'BOOKED';

-- Notes are personal data about one member: if that member is erased, the notes go too.
CREATE TABLE member_note (
  note_id              integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  member_id            integer     NOT NULL,
  note_text            text        NOT NULL,
  recorded_at          timestamptz NOT NULL DEFAULT now(),
  recorded_by_staff_id integer     NOT NULL,
  CONSTRAINT member_note_member_fk FOREIGN KEY (member_id)
    REFERENCES member (member_id) ON DELETE CASCADE,
  CONSTRAINT member_note_staff_fk FOREIGN KEY (recorded_by_staff_id)
    REFERENCES staff (staff_id) ON DELETE RESTRICT,
  CONSTRAINT member_note_text_not_blank CHECK (btrim(note_text) <> '')
);
